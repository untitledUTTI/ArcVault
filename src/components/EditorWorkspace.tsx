import React, { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import katex from 'katex';
import { Check, ClipboardPaste, Copy, Expand, GraduationCap, Layers, MessageSquarePlus, Pencil, Pin, PinOff, Plus, Scissors, Search, ShieldAlert, Sparkles, Type, X } from 'lucide-react';
import { AiInlineRevisionCard } from './AiInlineRevisionCard';
import {
  runAiInlineRevisionPipeline,
  type AiInlineRevisionResult,
  type InlineRevisionStage,
} from '../core/aiInlineRevision';
import {
  getCycleActionLabelKey,
  inspectSelectionCycle,
  resolveContainerBlockRange,
  type TextRange,
} from '../core/selectionScope';
import {
  createDefaultSectionConfig,
  createDefaultTocConfig,
  extractDocumentHeadingsForToc,
  formatPageNumberSample,
  parseStructureAnchorLine,
} from '../core/ooxml/documentLayoutEngine';
import {
  DocumentEditor,
  type AnchorGeometry,
  type DocumentEditorHandle,
  type EditorSelectionInfo,
} from './DocumentEditor';
import { AnnotationSidebar } from './AnnotationSidebar';
import { ArcLinkOverlay, type LinkCoordinates } from './ArcLinkOverlay';
import { OfficePreviewPane } from './OfficePreviewPane';
import { ResizeSash } from './ResizeSash';
import { PhrasebankCapsule } from './phrasebank/PhrasebankCapsule';
import { MobileQuickFormatBar } from './MobileQuickFormatBar';
import { DesktopCapsuleFormatPopover } from './DesktopCapsuleFormatPopover';
import { applyQuickFormatEdit, type QuickFormatCommandId, type QuickFormatOptions } from '../core/quickFormat';
import { RevisionSplitWorkspace } from './RevisionSplitWorkspace';
import {
  DEFAULT_ANNOTATION_FILTER,
  countAnnotationStats,
  filterAnnotations,
  isAnnotationFilterActive,
  type AnnotationFilterState,
} from '../core/annotationFilter';
import {
  DEFAULT_REVISION_STICKERS,
  JOURNAL_STRIP_STICKERS,
  createDefaultStickerTextStyle,
  getStickerCategory,
  loadCustomStickers,
  loadDocArchiveStickers,
  saveCustomStickers,
  saveDocArchiveStickers,
  type RevisionArchiveStickerItem,
  type RevisionStickerDef,
  type StickerCategory,
  type StickerTextStyle,
} from '../core/revisionStickers';
import { StickerPickerTabs } from './StickerPickerTabs';
import { StickerTextStyleControls } from './StickerTextStyleControls';
import { StickerVisual } from './StickerVisual';
import { normalizePhrasebankSettings } from '../core/phrasebank/phrasebankStorage';
import { computeAlignedScrollTargets } from '../core/annotationLayout';
import type { DocumentScrollState } from '../core/workspaceLayout';
import {
  formatShortcut,
  shouldHideRevisionPaneForKeyboard,
  type DeviceEnvironment,
} from '../platform/device';
import { registerBackHandler } from '../platform/backProtection';
import { startResizeDrag } from '../platform/resizeDrag';
import { getEnabledSkills } from '../core/skillRegistry';
import {
  applyAnnotationTextReplacement,
  extractParagraphAtOffset,
} from '../core/commandHistory';
import {
  type FreeCursorBounds,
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
} from '../core/freeCursor';
import type {
  AiPrivacyPolicy,
  AppSettings,
  ArchiveDocument,
  EditorFormat,
  HapticPattern,
  PhrasebankSettings,
} from '../types/archive';
import type { I18nDict } from '../i18n/dictionaries';

interface EditorWorkspaceProps {
  dict: I18nDict;
  doc: ArchiveDocument;
  activeFormat: EditorFormat;
  isPaperSpace: boolean;
  splitPreview: boolean;
  isFullscreen: boolean;
  rightSidebarCollapsed: boolean;
  previewWidth: number;
  annotationWidth: number;
  settings: AppSettings;
  effectiveAiPolicy: AiPrivacyPolicy;
  deviceEnv?: DeviceEnvironment;
  canUndo?: boolean;
  canRedo?: boolean;
  revisionMode?: boolean;
  onSetRevisionMode?: (open: boolean) => void;
  onExitRevisionGuardRef?: React.MutableRefObject<(() => boolean) | null>;
  onUndo?: () => void;
  onRedo?: () => void;
  onFormatChange?: (fmt: EditorFormat) => void;
  onToggleSplitPreview?: () => void;
  onSaveMilestone?: () => void;
  onOpenCameraScan?: () => void;
  onHaptic?: (pattern: HapticPattern) => void;
  initialScroll?: DocumentScrollState;
  onScrollPositionChange?: (docId: string, scroll: DocumentScrollState) => void;
  capsuleDismissed: boolean;
  onSetCapsuleDismissed: (dismissed: boolean) => void;
  onUpdatePhrasebankSettings: (patch: Partial<PhrasebankSettings>) => void;
  onNotify: (msg: string) => void;
  onResizePreview: (w: number) => void;
  onResizeAnnotation: (w: number) => void;
  onCycleAiPolicy: () => void;
  onTextChange: (nextText: string) => void;
  onAcceptRevision: (id: string) => void;
  onRejectRevision: (id: string) => void;
  onToggleResolveComment: (id: string) => void;
  onReplyComment: (id: string, text: string) => void;
  onAddAnnotation?: (params: {
    anchorStart: number;
    anchorEnd: number;
    originalText: string;
    commentText: string;
  }) => string | void;
  onApplyAiSuggestion: (id: string, rewrite: string) => void;
  onCommitAiInlineRevision?: (params: {
    targetFrom: number;
    targetTo: number;
    replacementText: string;
    matchedAnnotationIds: string[];
  }) => void;
  onBatchAcceptRevisions?: (targetIds?: string[]) => void;
  onBatchRejectRevisions?: (targetIds?: string[]) => void;
  onBatchResolveComments?: (targetIds?: string[]) => void;
  onOpenSkillsManager?: () => void;
  onOpenDocumentLayout?: (opts?: { tab?: 'structure' | 'sections' | 'toc'; sectionId?: string; tocId?: string }) => void;
  onInsertPageBreak?: () => void;
  onInsertSectionBreak?: () => void;
  onInsertToc?: () => void;
  onDeleteStructureAnchor?: (from: number, to: number) => void;
  insertAtCursorRef?: React.MutableRefObject<((snippet: string) => void) | null>;
  jumpToOffsetRef?: React.MutableRefObject<((offset: number) => void) | null>;
}

function formatFootnoteLabel(id: string): string {
  const short = id.replace(/^fn/i, '');
  return short || id;
}

let hasPlayedFirstInlineDemo = false;

interface AiInlineSessionState {
  id: string;
  phase: 'generating' | 'ready';
  stage: InlineRevisionStage;
  targetFrom: number;
  targetTo: number;
  containerFrom: number;
  containerTo: number;
  isSubParagraphSelection: boolean;
  originalContainerText: string;
  userInstruction: string;
  shouldAutoDemo: boolean;
  result: AiInlineRevisionResult | null;
}

function getMirrorSelectionOffsets(
  mirrorEl: HTMLElement | null,
  maxLen: number,
): { from: number; to: number; text: string; rect: DOMRect } | null {
  if (!mirrorEl || typeof window === 'undefined') return null;
  const sel = window.getSelection();
  if (!sel || sel.rangeCount === 0 || sel.isCollapsed) return null;
  const range = sel.getRangeAt(0);
  if (!mirrorEl.contains(range.startContainer) || !mirrorEl.contains(range.endContainer)) {
    return null;
  }
  const text = sel.toString();
  if (!text.trim()) return null;

  const walker = document.createTreeWalker(mirrorEl, NodeFilter.SHOW_TEXT);
  let pos = 0;
  let from = -1;
  let to = -1;
  let node = walker.nextNode();
  while (node) {
    const val = node.textContent ?? '';
    const cleanLen = val === '\u200B' ? 0 : val.length;
    if (node === range.startContainer) {
      from = pos + Math.min(cleanLen, range.startOffset);
    }
    if (node === range.endContainer) {
      to = pos + Math.min(cleanLen, range.endOffset);
      break;
    }
    pos += cleanLen;
    node = walker.nextNode();
  }
  if (from < 0 || to <= from) return null;
  const rect = range.getBoundingClientRect();
  return {
    from: Math.max(0, Math.min(maxLen, from)),
    to: Math.max(0, Math.min(maxLen, to)),
    text,
    rect,
  };
}

function renderInlinePreviewHtml(text: string): string {
  const escaped = text
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');

  const mathTokens: string[] = [];
  const withMathTokens = escaped.replace(/\$([^$\n]+)\$/g, (_, math) => {
    let rendered = math;
    try {
      rendered = katex.renderToString(math, { throwOnError: false });
    } catch {
      rendered = math;
    }
    const token = `\u0000MATH${mathTokens.length}\u0000`;
    mathTokens.push(rendered);
    return token;
  });

  const formatted = withMathTokens
    .replace(
      /(\[@(?:zotero|endnote):\d{3}\])/g,
      '<span class="cm-arc-citation-shield">$1</span>',
    )
    .replace(/\[\^([a-zA-Z0-9_-]+)\]/g, (_, id: string) => {
      const label = formatFootnoteLabel(id);
      return `<sup class="arc-footnote-ref" title="[^${id}]">[${label}]</sup>`;
    })
    .replace(/\*\*(.+?)\*\*/g, '<strong>$1</strong>');

  return formatted.replace(/\u0000MATH(\d+)\u0000/g, (_, idx) => mathTokens[Number(idx)] ?? '');
}

function renderPreviewBlock(
  blk: string,
  i: number,
  ctx?: {
    doc: ArchiveDocument;
    activeFormat: EditorFormat;
    isZh: boolean;
    onOpenDocumentLayout?: (opts?: { tab?: 'structure' | 'sections' | 'toc'; sectionId?: string; tocId?: string }) => void;
  },
): React.ReactNode {
  const t = blk.trim();
  if (!t) return null;
  const anchor = parseStructureAnchorLine(t);
  if (anchor && ctx) {
    if (anchor.kind === 'page-break') {
      return (
        <div key={i} className="arc-preview-struct-divider">
          <span className="cm-arc-struct-line" />
          <span className="cm-arc-struct-pill">
            {ctx.isZh ? '分页符 · Page Break' : 'Page Break'}
          </span>
          <span className="cm-arc-struct-line" />
        </div>
      );
    }
    if (anchor.kind === 'section-break') {
      const secId = anchor.id || 'sec-2';
      const sec =
        ctx.doc.layoutSidecar?.sections.find((s) => s.id === secId) ??
        createDefaultSectionConfig(secId, { breakType: anchor.breakType ?? 'nextPage' });
      const pnSample = sec.pageNumber.enabled && sec.pageNumber.format !== 'none'
        ? formatPageNumberSample(sec.pageNumber.format, sec.pageNumber.startAt)
        : ctx.isZh ? '无页码' : 'No#';
      return (
        <div
          key={i}
          className="arc-preview-struct-divider is-clickable"
          onClick={() => ctx.onOpenDocumentLayout?.({ tab: 'sections', sectionId: secId })}
        >
          <span className="cm-arc-struct-line is-double" />
          <span className="cm-arc-struct-pill is-interactive">
            {ctx.isZh ? '分节符' : 'Section'} ({sec.breakType}) ·{' '}
            {sec.orientation === 'landscape' ? (ctx.isZh ? '横向' : 'Landscape') : (ctx.isZh ? '纵向' : 'Portrait')} ·{' '}
            {pnSample}
          </span>
          <span className="cm-arc-struct-line is-double" />
        </div>
      );
    }
    if (anchor.kind === 'toc') {
      const tocId = anchor.id || 'toc-1';
      const toc =
        ctx.doc.layoutSidecar?.tocBlocks.find((tb) => tb.id === tocId) ??
        createDefaultTocConfig(tocId, ctx.isZh);
      const lo = anchor.minLevel ?? toc.minLevel;
      const hi = anchor.maxLevel ?? toc.maxLevel;
      const bodyStr = ctx.activeFormat === 'markdown' ? ctx.doc.markdownText : ctx.doc.latexText;
      const headings = extractDocumentHeadingsForToc(bodyStr, ctx.activeFormat, lo, hi);
      return (
        <div
          key={i}
          className="arc-preview-struct-toc"
          onClick={() => ctx.onOpenDocumentLayout?.({ tab: 'toc', tocId })}
        >
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 6 }}>
            <strong style={{ fontSize: 13 }}>{toc.title || (ctx.isZh ? '目录' : 'Table of Contents')}</strong>
            <span className="cm-arc-struct-toc-badge">H{lo}–H{hi}</span>
          </div>
          {headings.length === 0 ? (
            <div style={{ fontSize: 11.5, color: 'var(--text-muted)' }}>
              {ctx.isZh ? '暂无匹配标题' : 'No matching headings'}
            </div>
          ) : (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 3 }}>
              {headings.map((h, hiIdx) => (
                <div
                  key={`${h.offset}-${hiIdx}`}
                  style={{
                    display: 'flex',
                    alignItems: 'baseline',
                    gap: 6,
                    paddingLeft: Math.max(0, h.level - lo) * 14,
                    fontSize: 12,
                  }}
                >
                  <span>{h.text}</span>
                  <span className="cm-arc-struct-toc-dots" />
                  {toc.showPageNumbers && (
                    <span style={{ fontSize: 11, color: 'var(--text-muted)' }}>{hiIdx + 1}</span>
                  )}
                </div>
              ))}
            </div>
          )}
        </div>
      );
    }
  }
  if (t.startsWith('$$') && t.endsWith('$$')) {
    const math = t.slice(2, -2).trim();
    return (
      <div
        key={i}
        style={{ margin: '12px 0', textAlign: 'center', overflowX: 'auto' }}
        dangerouslySetInnerHTML={{
          __html: katex.renderToString(math, { displayMode: true, throwOnError: false }),
        }}
      />
    );
  }
  if (t.startsWith('# ')) {
    return <h1 key={i} dangerouslySetInnerHTML={{ __html: renderInlinePreviewHtml(t.slice(2)) }} />;
  }
  if (t.startsWith('## ')) {
    return <h2 key={i} dangerouslySetInnerHTML={{ __html: renderInlinePreviewHtml(t.slice(3)) }} />;
  }
  if (t.startsWith('### ')) {
    return <h3 key={i} dangerouslySetInnerHTML={{ __html: renderInlinePreviewHtml(t.slice(4)) }} />;
  }
  if (t.startsWith('|')) {
    const rows = t
      .split('\n')
      .filter((r) => r.trim().startsWith('|'))
      .map((r) => r.trim().slice(1, -1).split('|').map((c) => c.trim()))
      .filter((cells) => !cells.every((c) => /^:?-+:?$/.test(c)));
    if (rows.length > 0) {
      return (
        <div key={i} className="arc-preview-table-wrap">
          <table>
            <thead>
              <tr>
                {rows[0].map((c, ci) => (
                  <th key={ci} dangerouslySetInnerHTML={{ __html: renderInlinePreviewHtml(c) }} />
                ))}
              </tr>
            </thead>
            <tbody>
              {rows.slice(1).map((r, ri) => (
                <tr key={ri}>
                  {r.map((c, ci) => (
                    <td key={ci} dangerouslySetInnerHTML={{ __html: renderInlinePreviewHtml(c) }} />
                  ))}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      );
    }
  }
  const fnLines = t.split('\n');
  if (fnLines.every((line) => /^\[\^([a-zA-Z0-9_-]+)\]:\s*(.*)$/.test(line.trim()))) {
    return (
      <div key={i} className="arc-footnote-list">
        {fnLines.map((line, li) => {
          const m = line.trim().match(/^\[\^([a-zA-Z0-9_-]+)\]:\s*(.*)$/);
          if (!m) return null;
          return (
            <div key={li} className="arc-footnote-def">
              <span className="arc-footnote-label" title={`[^${m[1]}]`}>
                [{formatFootnoteLabel(m[1])}]
              </span>
              <span dangerouslySetInnerHTML={{ __html: renderInlinePreviewHtml(m[2]) }} />
            </div>
          );
        })}
      </div>
    );
  }
  return <p key={i} dangerouslySetInnerHTML={{ __html: renderInlinePreviewHtml(t) }} />;
}

export const EditorWorkspace: React.FC<EditorWorkspaceProps> = ({
  dict,
  doc,
  activeFormat,
  isPaperSpace,
  splitPreview,
  isFullscreen,
  rightSidebarCollapsed,
  previewWidth,
  annotationWidth,
  settings,
  effectiveAiPolicy,
  deviceEnv,
  canUndo = false,
  canRedo = false,
  revisionMode = false,
  onSetRevisionMode,
  onExitRevisionGuardRef,
  onUndo,
  onRedo,
  onFormatChange,
  onToggleSplitPreview,
  onSaveMilestone,
  onOpenCameraScan,
  onHaptic,
  initialScroll,
  onScrollPositionChange,
  capsuleDismissed,
  onSetCapsuleDismissed,
  onUpdatePhrasebankSettings,
  onNotify,
  onResizePreview,
  onResizeAnnotation,
  onCycleAiPolicy,
  onTextChange,
  onAcceptRevision,
  onRejectRevision,
  onToggleResolveComment,
  onReplyComment,
  onAddAnnotation,
  onApplyAiSuggestion,
  onCommitAiInlineRevision,
  onBatchAcceptRevisions,
  onBatchRejectRevisions,
  onBatchResolveComments,
  onOpenSkillsManager,
  onOpenDocumentLayout,
  onInsertPageBreak,
  onInsertSectionBreak,
  onInsertToc,
  onDeleteStructureAnchor,
  insertAtCursorRef,
  jumpToOffsetRef,
}) => {
  const enabledSkills = useMemo(() => getEnabledSkills(settings.skills), [settings.skills]);
  const pbSettings = useMemo(
    () => normalizePhrasebankSettings(settings.phrasebank),
    [settings.phrasebank],
  );
  const capsuleScopeMatches = pbSettings.scope === 'all-spaces' || isPaperSpace;
  const capsuleActive =
    pbSettings.enabled && capsuleScopeMatches && !capsuleDismissed && !doc.officePreview;

  const workspaceRef = useRef<HTMLDivElement>(null);
  const editorScrollRef = useRef<HTMLDivElement>(null);
  const previewScrollRef = useRef<HTMLDivElement>(null);
  const annotationScrollRef = useRef<HTMLDivElement>(null);
  const documentEditorRef = useRef<DocumentEditorHandle>(null);

  useEffect(() => {
    if (insertAtCursorRef) {
      insertAtCursorRef.current = (snippet: string) => {
        if (documentEditorRef.current) {
          documentEditorRef.current.insertAtCursor(snippet);
          return;
        }
        const sep = currentText && !currentText.endsWith('\n') ? '\n\n' : '';
        onTextChange(`${currentText}${sep}${snippet}`);
      };
    }
    if (jumpToOffsetRef) {
      jumpToOffsetRef.current = (offset: number) => {
        documentEditorRef.current?.selectAndScrollTo(offset, offset, true);
      };
    }
    return () => {
      if (insertAtCursorRef) insertAtCursorRef.current = null;
      if (jumpToOffsetRef) jumpToOffsetRef.current = null;
    };
  });

  const initialScrollRef = useRef(initialScroll);
  initialScrollRef.current = initialScroll;
  const onScrollChangeRef = useRef(onScrollPositionChange);
  onScrollChangeRef.current = onScrollPositionChange;
  const isRestoringScrollRef = useRef(false);
  const scrollSaveTimerRef = useRef<number | null>(null);

  const [selectionInfo, setSelectionInfo] = useState<EditorSelectionInfo | null>(null);
  const [splitRatio, setSplitRatio] = useState(0.5);
  const [splitLayoutOverride, setSplitLayoutOverride] = useState<'left-right' | 'top-bottom' | null>(() => {
    try {
      const saved = localStorage.getItem('arcvault_revision_split_layout_v1');
      return saved === 'left-right' || saved === 'top-bottom' ? saved : null;
    } catch {
      return null;
    }
  });
  const [splitLayoutMenu, setSplitLayoutMenu] = useState<{ x: number; y: number } | null>(null);
  const splitLayoutMenuRef = useRef<HTMLDivElement>(null);
  const [longPressMenu, setLongPressMenu] = useState<{
    x: number;
    y: number;
    annotationId: string | null;
    hasSelection?: boolean;
    selectedText?: string;
    selectionFrom?: number;
    selectionTo?: number;
  } | null>(null);
  const [capsuleFormatOpen, setCapsuleFormatOpen] = useState(false);
  const [capsulePinned, setCapsulePinned] = useState(false);
  const [capsuleHovered, setCapsuleHovered] = useState(false);
  const longPressCapsuleRef = useRef<HTMLDivElement>(null);
  const capsulePopoverRef = useRef<HTMLDivElement>(null);
  const [capsuleLayout, setCapsuleLayout] = useState<{
    left: number;
    top: number;
    popoverLeft: number;
    popoverMaxHeight: number;
    placement: 'top' | 'bottom';
  } | null>(null);
  const [pendingCommentDraft, setPendingCommentDraft] = useState<{
    anchorStart: number;
    anchorEnd: number;
    originalText: string;
    commentText: string;
  } | null>(null);
  const [fallbackKeyboardOpen, setFallbackKeyboardOpen] = useState(false);
  const [keyboardFocusZone, setKeyboardFocusZone] = useState<'original' | 'revision' | null>(null);
  const revisionSplitRef = useRef<HTMLDivElement>(null);
  const revisionParaScrollRef = useRef<HTMLDivElement>(null);
  const activeParaTextareaRef = useRef<HTMLTextAreaElement>(null);
  const paraTextareaMapRef = useRef<Map<number, HTMLTextAreaElement>>(new Map());
  const paraMirrorMapRef = useRef<Map<number, HTMLDivElement>>(new Map());
  const lastRevTapRef = useRef<{ paraStart: number; time: number; x: number; y: number } | null>(null);
  const longPressFiredRevRef = useRef(false);

  // Shared sticker library & per-doc archive stickers
  const [customStickers, setCustomStickers] = useState<RevisionStickerDef[]>(loadCustomStickers);
  const [archiveStickers, setArchiveStickers] = useState<RevisionArchiveStickerItem[]>(() =>
    loadDocArchiveStickers(doc.id),
  );
  useEffect(() => {
    setArchiveStickers(loadDocArchiveStickers(doc.id));
  }, [doc.id]);
  useEffect(() => {
    saveCustomStickers(customStickers);
  }, [customStickers]);
  useEffect(() => {
    saveDocArchiveStickers(doc.id, archiveStickers);
  }, [doc.id, archiveStickers]);
  const allStickers = useMemo(
    () => [...JOURNAL_STRIP_STICKERS, ...DEFAULT_REVISION_STICKERS, ...customStickers],
    [customStickers],
  );

  // Paragraph editing & dirty confirmation state in Revision Mode
  const [editingParaStart, setEditingParaStart] = useState<number | null>(null);
  const paraSessionRef = useRef<{
    paraStart: number;
    annId: string;
    originalFullText: string;
    originalParaText: string;
    latestParaText: string;
    dirty: boolean;
  } | null>(null);
  const [pendingParaConfirm, setPendingParaConfirm] = useState<{
    paraStart: number;
    annId: string;
    originalFullText: string;
    originalParaText: string;
    latestParaText: string;
    step: 'confirm' | 'pick-sticker';
    revertConfirm: boolean;
    pickedStickerId: string;
    pickerTab: StickerCategory;
    textOverlay: StickerTextStyle;
    showTextCustomizer: boolean;
    userTouchedColor: boolean;
    nextAnnId?: string;
    exitRevisionAfter?: boolean;
  } | null>(null);
  const suppressBlurConfirmRef = useRef(false);
  const prevKeyboardOpenRef = useRef(false);

  // Detect soft keyboard open/close via deviceEnv (with local visualViewport fallback)
  useEffect(() => {
    if (deviceEnv !== undefined || typeof window === 'undefined') {
      setFallbackKeyboardOpen(false);
      return;
    }
    const baseHeightRef = { current: window.visualViewport?.height ?? window.innerHeight };
    const baseWidthRef = { current: window.visualViewport?.width ?? window.innerWidth };
    const checkViewport = () => {
      const vv = window.visualViewport;
      const currentH = vv ? vv.height : window.innerHeight;
      const currentW = vv ? vv.width : window.innerWidth;
      if (Math.abs(currentW - baseWidthRef.current) > 40) {
        baseWidthRef.current = currentW;
        baseHeightRef.current = currentH;
      } else if (currentH > baseHeightRef.current) {
        baseHeightRef.current = currentH;
      }
      const layoutDelta = vv ? Math.max(0, window.innerHeight - vv.height - vv.offsetTop) : 0;
      const delta = Math.max(baseHeightRef.current - currentH, layoutDelta);
      setFallbackKeyboardOpen(delta > 120);
    };
    checkViewport();
    const vv = window.visualViewport;
    vv?.addEventListener('resize', checkViewport);
    vv?.addEventListener('scroll', checkViewport);
    window.addEventListener('resize', checkViewport);
    window.addEventListener('orientationchange', checkViewport);
    return () => {
      vv?.removeEventListener('resize', checkViewport);
      vv?.removeEventListener('scroll', checkViewport);
      window.removeEventListener('resize', checkViewport);
      window.removeEventListener('orientationchange', checkViewport);
    };
  }, [deviceEnv]);

  const keyboardOpen = deviceEnv ? deviceEnv.keyboardOpen : fallbackKeyboardOpen;

  useEffect(() => {
    if (!keyboardOpen) {
      setKeyboardFocusZone(null);
    }
  }, [keyboardOpen]);
  const [anchors, setAnchors] = useState<Record<string, AnchorGeometry>>({});
  const [cardRects, setCardRects] = useState<Record<string, { top: number; height: number }>>({});
  const [hoveredId, setHoveredId] = useState<string | null>(null);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [annFilter, setAnnFilter] = useState<AnnotationFilterState>(DEFAULT_ANNOTATION_FILTER);
  const [editorScrollHeight, setEditorScrollHeight] = useState<number>(400);
  const [scrollTick, setScrollTick] = useState<number>(0);

  const filteredAnnotations = useMemo(
    () => filterAnnotations(doc.annotations, annFilter),
    [doc.annotations, annFilter],
  );
  const annStats = useMemo(() => countAnnotationStats(doc.annotations), [doc.annotations]);
  const filteredStats = useMemo(
    () => countAnnotationStats(filteredAnnotations),
    [filteredAnnotations],
  );
  const filterActive = isAnnotationFilterActive(annFilter);

  const anchorsRef = useRef(anchors);
  anchorsRef.current = anchors;
  const cardRectsRef = useRef(cardRects);
  cardRectsRef.current = cardRects;
  const annotationsRef = useRef(doc.annotations);
  annotationsRef.current = doc.annotations;
  const scrollRafRef = useRef<number | null>(null);
  const programmaticScrollUntilRef = useRef(0);
  const lastEditorScrollTopRef = useRef(0);
  const alignRefineTimerRef = useRef<number | null>(null);

  const currentText = activeFormat === 'markdown' ? doc.markdownText : doc.latexText;
  const aiInlineEnabled = settings.aiInlineRevisionEnabled ?? true;
  const [aiInlineSession, setAiInlineSession] = useState<AiInlineSessionState | null>(null);
  const capsuleAnchorRangeRef = useRef<TextRange | null>(null);
  const [capsulePromptExpanded, setCapsulePromptExpanded] = useState(false);
  const [capsuleInstruction, setCapsuleInstruction] = useState('');
  const inlineGenRunIdRef = useRef(0);

  // Reset active selection and filters when switching documents
  useEffect(() => {
    setSelectedId(null);
    setHoveredId(null);
    setSelectionInfo(null);
    setAnnFilter(DEFAULT_ANNOTATION_FILTER);
    setAiInlineSession(null);
    capsuleAnchorRangeRef.current = null;
    setCapsulePromptExpanded(false);
    setCapsuleInstruction('');
  }, [doc.id]);

  useEffect(() => {
    if (!longPressMenu) {
      setCapsulePromptExpanded(false);
      setCapsuleInstruction('');
    }
  }, [longPressMenu]);

  const openSelectionCapsule = useCallback(
    (info: {
      x: number;
      y: number;
      annotationId: string | null;
      hasSelection?: boolean;
      selectedText?: string;
      selectionFrom?: number;
      selectionTo?: number;
    }) => {
      if (
        info.hasSelection &&
        info.selectionFrom !== undefined &&
        info.selectionTo !== undefined &&
        info.selectionTo > info.selectionFrom
      ) {
        capsuleAnchorRangeRef.current = {
          from: info.selectionFrom,
          to: info.selectionTo,
        };
      }
      setCapsulePromptExpanded(false);
      setCapsuleInstruction('');
      setLongPressMenu(info);
    },
    [],
  );

  const capsuleCycleState = useMemo(() => {
    if (
      !longPressMenu?.hasSelection ||
      longPressMenu.selectionFrom === undefined ||
      longPressMenu.selectionTo === undefined ||
      longPressMenu.selectionTo <= longPressMenu.selectionFrom
    ) {
      return null;
    }
    const curRange: TextRange = {
      from: longPressMenu.selectionFrom,
      to: longPressMenu.selectionTo,
    };
    const anchor = capsuleAnchorRangeRef.current ?? curRange;
    return inspectSelectionCycle(currentText, anchor, curRange, activeFormat);
  }, [longPressMenu, currentText, activeFormat]);

  const handleCycleSelectionScope = useCallback(() => {
    if (!capsuleCycleState || !longPressMenu) return;
    onHaptic?.('selection');
    const { nextRange } = capsuleCycleState;
    const nextText = currentText.slice(nextRange.from, nextRange.to);
    if (!revisionMode) {
      documentEditorRef.current?.selectAndScrollTo(nextRange.from, nextRange.to, true);
    } else if (editingParaStart !== null) {
      const ta = paraTextareaMapRef.current.get(editingParaStart);
      if (
        ta &&
        nextRange.from >= editingParaStart &&
        nextRange.to <= editingParaStart + ta.value.length
      ) {
        ta.focus();
        ta.setSelectionRange(
          nextRange.from - editingParaStart,
          nextRange.to - editingParaStart,
        );
      }
    }
    setLongPressMenu((prev) =>
      prev
        ? {
            ...prev,
            hasSelection: nextRange.to > nextRange.from,
            selectedText: nextText,
            selectionFrom: nextRange.from,
            selectionTo: nextRange.to,
          }
        : prev,
    );
  }, [capsuleCycleState, longPressMenu, currentText, revisionMode, editingParaStart, onHaptic]);

  const executeAiInlineGeneration = useCallback(
    async (opts: {
      targetFrom: number;
      targetTo: number;
      userInstruction: string;
      isRegenerate?: boolean;
    }) => {
      if (doc.isSealed) return;
      if (effectiveAiPolicy === 'disabled' && settings.aiProvider !== 'offline-smart') {
        onNotify(
          settings.locale === 'zh-CN'
            ? '当前文档已禁用 AI 访问，请在顶部安全策略中切换后重试。'
            : 'AI access is disabled for this document.',
        );
        return;
      }

      const runId = ++inlineGenRunIdRef.current;
      const { containerFrom, containerTo, isSubParagraphSelection } = resolveContainerBlockRange(
        currentText,
        opts.targetFrom,
        opts.targetTo,
        activeFormat,
      );
      const originalContainerText = currentText.slice(containerFrom, containerTo);
      const shouldAutoDemo = !opts.isRegenerate && !hasPlayedFirstInlineDemo;

      setLongPressMenu(null);
      setCapsuleFormatOpen(false);
      setEditingParaStart(null);
      setAiInlineSession({
        id: `ai_rev_${runId}_${Date.now()}`,
        phase: 'generating',
        stage: 'skills',
        targetFrom: opts.targetFrom,
        targetTo: opts.targetTo,
        containerFrom,
        containerTo,
        isSubParagraphSelection,
        originalContainerText,
        userInstruction: opts.userInstruction,
        shouldAutoDemo,
        result: null,
      });

      try {
        const result = await runAiInlineRevisionPipeline({
          fullText: currentText,
          targetFrom: opts.targetFrom,
          targetTo: opts.targetTo,
          containerFrom,
          containerTo,
          isSubParagraphSelection,
          format: activeFormat,
          settings,
          policy: effectiveAiPolicy,
          annotations: doc.annotations,
          citationsSidecar: doc.citationsSidecar,
          userInstruction: opts.userInstruction,
          onStageChange: (stage) => {
            if (inlineGenRunIdRef.current !== runId) return;
            setAiInlineSession((prev) => (prev ? { ...prev, stage } : null));
          },
        });

        if (inlineGenRunIdRef.current !== runId) return;

        if (result.phrasebankFallback) {
          onNotify(dict.annotations.inlineAi.phrasebankFallbackToast);
        }

        setAiInlineSession((prev) =>
          prev
            ? {
                ...prev,
                phase: 'ready',
                stage: 'coherence',
                result,
              }
            : null,
        );
      } catch (err) {
        if (inlineGenRunIdRef.current !== runId) return;
        setAiInlineSession(null);
        onNotify(
          err instanceof Error
            ? err.message
            : settings.locale === 'zh-CN'
              ? 'AI 修改生成失败，请稍后重试。'
              : 'AI revision generation failed.',
        );
      }
    },
    [
      doc.isSealed,
      doc.annotations,
      doc.citationsSidecar,
      effectiveAiPolicy,
      settings,
      currentText,
      activeFormat,
      onNotify,
      dict.annotations.inlineAi.phrasebankFallbackToast,
    ],
  );

  const renderAiInlineCard = useCallback(() => {
    if (!aiInlineSession) return null;
    const isZhLocal = settings.locale === 'zh-CN';
    return (
      <AiInlineRevisionCard
        theme={settings.theme}
        monet={settings.monet}
        isZh={isZhLocal}
        phase={aiInlineSession.phase}
        stage={aiInlineSession.stage}
        originalContainerText={aiInlineSession.originalContainerText}
        result={aiInlineSession.result}
        shouldAutoDemo={aiInlineSession.shouldAutoDemo}
        onAutoDemoFinished={() => {
          hasPlayedFirstInlineDemo = true;
        }}
        onConfirmReplace={() => {
          if (!aiInlineSession.result) return;
          if (aiInlineSession.shouldAutoDemo) {
            hasPlayedFirstInlineDemo = true;
          }
          onCommitAiInlineRevision?.({
            targetFrom: aiInlineSession.targetFrom,
            targetTo: aiInlineSession.targetTo,
            replacementText: aiInlineSession.result.revisedTargetText,
            matchedAnnotationIds: aiInlineSession.result.matchedAnnotationIds,
          });
          setAiInlineSession(null);
        }}
        onRegenerate={() => {
          hasPlayedFirstInlineDemo = true;
          void executeAiInlineGeneration({
            targetFrom: aiInlineSession.targetFrom,
            targetTo: aiInlineSession.targetTo,
            userInstruction: aiInlineSession.userInstruction,
            isRegenerate: true,
          });
        }}
        onDiscard={() => {
          inlineGenRunIdRef.current += 1;
          setAiInlineSession(null);
        }}
        onHaptic={onHaptic}
        onHeightChange={() => {
          documentEditorRef.current?.requestLayoutMeasure();
        }}
        labels={{
          thinkingSkills: dict.annotations.inlineAi.thinkingSkills,
          thinkingPhrasebank: dict.annotations.inlineAi.thinkingPhrasebank,
          thinkingConstraints: dict.annotations.inlineAi.thinkingConstraints,
          thinkingCoherence: dict.annotations.inlineAi.thinkingCoherence,
          phrasebankMatched: dict.annotations.inlineAi.phrasebankMatched,
          phrasebankFallback: dict.annotations.inlineAi.phrasebankFallback,
          tabOriginal: dict.annotations.inlineAi.tabOriginal,
          tabAi: dict.annotations.inlineAi.tabAi,
          swipeHint: dict.annotations.inlineAi.swipeHint,
          confirmReplace: dict.annotations.inlineAi.confirmReplace,
          regenerate: dict.annotations.inlineAi.regenerate,
          discard: dict.annotations.inlineAi.discard,
        }}
      />
    );
  }, [
    aiInlineSession,
    settings.theme,
    settings.monet,
    settings.locale,
    dict.annotations.inlineAi,
    onCommitAiInlineRevision,
    executeAiInlineGeneration,
    onHaptic,
  ]);

  // Collapse if the selected annotation is removed (e.g., Undo)
  useEffect(() => {
    if (selectedId && !doc.annotations.some((a) => a.id === selectedId)) {
      setSelectedId(null);
    }
  }, [doc.annotations, selectedId]);

  // Allow Escape key to collapse the currently expanded card
  useEffect(() => {
    if (!selectedId) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        setSelectedId(null);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [selectedId]);

  const scheduleScrollTick = useCallback(() => {
    if (scrollRafRef.current !== null) return;
    scrollRafRef.current = requestAnimationFrame(() => {
      scrollRafRef.current = null;
      setScrollTick((t) => t + 1);
    });
  }, []);

  useEffect(() => {
    return () => {
      if (scrollRafRef.current !== null) {
        cancelAnimationFrame(scrollRafRef.current);
      }
      if (alignRefineTimerRef.current !== null) {
        window.clearTimeout(alignRefineTimerRef.current);
      }
    };
  }, []);

  // Keep right annotation canvas height synced with editor height using a single reused ResizeObserver
  useEffect(() => {
    let rafId: number | null = null;
    const syncEditorHeight = () => {
      const ed = editorScrollRef.current;
      if (!ed) return;
      const nextH = ed.scrollHeight;
      setEditorScrollHeight((prev) => (Math.abs(prev - nextH) > 1 ? nextH : prev));
    };
    syncEditorHeight();

    const onResize = () => {
      if (rafId !== null) return;
      rafId = requestAnimationFrame(() => {
        rafId = null;
        syncEditorHeight();
        scheduleScrollTick();
      });
    };
    window.addEventListener('resize', onResize);

    let ro: ResizeObserver | null = null;
    const inner = editorScrollRef.current?.firstElementChild;
    if (typeof ResizeObserver !== 'undefined' && inner) {
      ro = new ResizeObserver(() => {
        if (rafId !== null) return;
        rafId = requestAnimationFrame(() => {
          rafId = null;
          syncEditorHeight();
        });
      });
      ro.observe(inner);
    }

    return () => {
      window.removeEventListener('resize', onResize);
      ro?.disconnect();
      if (rafId !== null) cancelAnimationFrame(rafId);
    };
  }, [doc.id, activeFormat, scheduleScrollTick]);

  const alignViewportToAnnotation = useCallback((id: string, source: 'editor' | 'card') => {
    if (alignRefineTimerRef.current !== null) {
      window.clearTimeout(alignRefineTimerRef.current);
      alignRefineTimerRef.current = null;
    }

    const resolveAnchorTop = (): number | null => {
      const cached = anchorsRef.current[id];
      if (cached) return cached.top;
      const ann = annotationsRef.current.find((a) => a.id === id);
      if (!ann) return null;
      return documentEditorRef.current?.getPositionTop(ann.anchorStart) ?? null;
    };

    // Wait two frames so AnnotationSidebar commits expanded card heights and cardRectsRef updates
    requestAnimationFrame(() => {
      requestAnimationFrame(() => {
        const editorEl = editorScrollRef.current;
        const annEl = annotationScrollRef.current;
        const anchorTop = resolveAnchorTop();
        if (!editorEl || !annEl || anchorTop === null) return;

        const cardRect = cardRectsRef.current[id] ?? null;
        const plan = computeAlignedScrollTargets({
          source,
          anchorTop,
          cardTop: cardRect?.top ?? null,
          cardHeight: cardRect?.height,
          editorScrollTop: editorEl.scrollTop,
          editorClientHeight: editorEl.clientHeight,
          editorScrollHeight: editorEl.scrollHeight,
          annScrollTop: annEl.scrollTop,
          annClientHeight: annEl.clientHeight,
          annScrollHeight: annEl.scrollHeight,
        });

        programmaticScrollUntilRef.current = performance.now() + 750;

        if (plan.shouldScrollEditor) {
          editorEl.scrollTo({ top: plan.editorScrollTop, behavior: 'smooth' });
          lastEditorScrollTopRef.current = plan.editorScrollTop;
        }
        if (plan.shouldScrollAnnotation) {
          annEl.scrollTo({ top: plan.annotationScrollTop, behavior: 'smooth' });
        }

        // Refine after CodeMirror finishes measuring wrapped lines at the destination
        if (source === 'card' && plan.shouldScrollEditor) {
          alignRefineTimerRef.current = window.setTimeout(() => {
            alignRefineTimerRef.current = null;
            const ed = editorScrollRef.current;
            const an = annotationScrollRef.current;
            const ann = annotationsRef.current.find((a) => a.id === id);
            if (!ed || !ann) return;
            const exactTop =
              documentEditorRef.current?.getPositionTop(ann.anchorStart) ??
              anchorsRef.current[id]?.top ??
              null;
            if (exactTop === null) return;
            const viewTop = ed.scrollTop;
            const viewBottom = viewTop + ed.clientHeight;
            const inComfortZone =
              exactTop >= viewTop + 32 &&
              exactTop <= Math.max(viewTop + 80, viewBottom - 120);
            if (!inComfortZone) {
              const latestCard = cardRectsRef.current[id] ?? null;
              const refined = computeAlignedScrollTargets({
                source: 'card',
                anchorTop: exactTop,
                cardTop: latestCard?.top ?? null,
                cardHeight: latestCard?.height,
                editorScrollTop: ed.scrollTop,
                editorClientHeight: ed.clientHeight,
                editorScrollHeight: ed.scrollHeight,
                annScrollTop: an?.scrollTop ?? 0,
                annClientHeight: an?.clientHeight ?? ed.clientHeight,
                annScrollHeight: an?.scrollHeight ?? ed.scrollHeight,
              });
              programmaticScrollUntilRef.current = performance.now() + 500;
              if (refined.shouldScrollEditor) {
                ed.scrollTo({ top: refined.editorScrollTop, behavior: 'smooth' });
                lastEditorScrollTopRef.current = refined.editorScrollTop;
              }
              if (an && refined.shouldScrollAnnotation) {
                an.scrollTo({ top: refined.annotationScrollTop, behavior: 'smooth' });
              }
            }
          }, 300);
        }
      });
    });
  }, []);

  const handleCardRectsMeasured = useCallback(
    (next: Record<string, { top: number; height: number }>) => {
      setCardRects((prev) => {
        const prevKeys = Object.keys(prev);
        const nextKeys = Object.keys(next);
        if (prevKeys.length === nextKeys.length) {
          let same = true;
          for (const k of nextKeys) {
            if (
              !prev[k] ||
              Math.abs(prev[k].top - next[k].top) > 1 ||
              Math.abs(prev[k].height - next[k].height) > 1
            ) {
              same = false;
              break;
            }
          }
          if (same) return prev;
        }
        return next;
      });
    },
    [],
  );

  // Compute Arc-Link curve coordinates in workspace coordinate space
  const activeId = hoveredId ?? selectedId;
  const activeAnn = useMemo(
    () => doc.annotations.find((a) => a.id === activeId) ?? null,
    [doc.annotations, activeId],
  );

  const linkCoords: LinkCoordinates | null = useMemo(() => {
    void scrollTick;
    if (!activeId || !workspaceRef.current || !editorScrollRef.current || !annotationScrollRef.current) {
      return null;
    }
    const anchor = anchors[activeId];
    const card = cardRects[activeId];
    if (!anchor || !card) return null;

    const wsRect = workspaceRef.current.getBoundingClientRect();
    const edRect = editorScrollRef.current.getBoundingClientRect();
    const anRect = annotationScrollRef.current.getBoundingClientRect();

    const x1 = edRect.left - wsRect.left + Math.min(edRect.width - 14, anchor.right + 4);
    const y1 = edRect.top - wsRect.top + (anchor.top - editorScrollRef.current.scrollTop) + 10;

    const x2 = anRect.left - wsRect.left + 16;
    const y2 = anRect.top - wsRect.top + (card.top + 16 - annotationScrollRef.current.scrollTop) + 18;

    return { x1, y1, x2, y2 };
  }, [activeId, anchors, cardRects, scrollTick]);

  const flushScrollPosition = useCallback((targetDocId: string) => {
    if (scrollSaveTimerRef.current !== null) {
      window.clearTimeout(scrollSaveTimerRef.current);
      scrollSaveTimerRef.current = null;
    }
    if (isRestoringScrollRef.current) return;
    onScrollChangeRef.current?.(targetDocId, {
      editorScrollTop: Math.max(0, Math.round(editorScrollRef.current?.scrollTop ?? 0)),
      previewScrollTop: Math.max(0, Math.round(previewScrollRef.current?.scrollTop ?? 0)),
      annotationScrollTop: Math.max(0, Math.round(annotationScrollRef.current?.scrollTop ?? 0)),
      updatedAt: Date.now(),
    });
  }, []);

  const scheduleScrollSave = useCallback(() => {
    if (isRestoringScrollRef.current) return;
    if (scrollSaveTimerRef.current !== null) {
      window.clearTimeout(scrollSaveTimerRef.current);
    }
    const targetDocId = doc.id;
    scrollSaveTimerRef.current = window.setTimeout(() => {
      scrollSaveTimerRef.current = null;
      flushScrollPosition(targetDocId);
    }, 140);
  }, [doc.id, flushScrollPosition]);

  // Restore saved scroll positions when switching documents or editor formats
  useEffect(() => {
    const saved = initialScrollRef.current;
    const targetEdTop = saved?.editorScrollTop ?? 0;
    const targetPrevTop = saved?.previewScrollTop ?? 0;
    const targetAnnTop = saved?.annotationScrollTop ?? targetEdTop;

    isRestoringScrollRef.current = true;
    const applyTargets = () => {
      if (editorScrollRef.current) {
        editorScrollRef.current.scrollTop = targetEdTop;
        lastEditorScrollTopRef.current = editorScrollRef.current.scrollTop;
      }
      if (previewScrollRef.current) previewScrollRef.current.scrollTop = targetPrevTop;
      if (annotationScrollRef.current) annotationScrollRef.current.scrollTop = targetAnnTop;
    };

    let raf1 = 0;
    let raf2 = 0;
    raf1 = requestAnimationFrame(() => {
      applyTargets();
      raf2 = requestAnimationFrame(() => {
        applyTargets();
        scheduleScrollTick();
      });
    });

    const settleTimer = window.setTimeout(() => {
      applyTargets();
      isRestoringScrollRef.current = false;
      scheduleScrollTick();
    }, 110);

    const onBeforeUnload = () => {
      isRestoringScrollRef.current = false;
      flushScrollPosition(doc.id);
    };
    window.addEventListener('beforeunload', onBeforeUnload);

    return () => {
      cancelAnimationFrame(raf1);
      cancelAnimationFrame(raf2);
      window.clearTimeout(settleTimer);
      window.removeEventListener('beforeunload', onBeforeUnload);
      if (scrollSaveTimerRef.current !== null) {
        window.clearTimeout(scrollSaveTimerRef.current);
        scrollSaveTimerRef.current = null;
      }
      isRestoringScrollRef.current = false;
      flushScrollPosition(doc.id);
    };
  }, [doc.id, activeFormat, flushScrollPosition, scheduleScrollTick]);

  // Sync scroll gently by delta between editor and annotation sidebar (skipping programmatic alignment)
  const handleEditorScroll = () => {
    const editorEl = editorScrollRef.current;
    const annEl = annotationScrollRef.current;
    if (editorEl) {
      const currentTop = editorEl.scrollTop;
      const delta = currentTop - lastEditorScrollTopRef.current;
      lastEditorScrollTopRef.current = currentTop;

      if (
        !isRestoringScrollRef.current &&
        performance.now() >= programmaticScrollUntilRef.current &&
        annEl &&
        delta !== 0
      ) {
        const annMax = Math.max(0, annEl.scrollHeight - annEl.clientHeight);
        annEl.scrollTop = Math.max(0, Math.min(annMax, annEl.scrollTop + delta));
      }
    }
    scheduleScrollTick();
    scheduleScrollSave();
  };

  const handlePreviewScroll = () => {
    scheduleScrollSave();
  };

  const handleAnnotationScroll = () => {
    scheduleScrollTick();
    scheduleScrollSave();
  };

  const previewBlocks = useMemo(() => currentText.split(/\n{2,}/), [currentText]);

  const isPhone = Boolean(deviceEnv?.isPhone);
  const isTabletPortrait = Boolean(deviceEnv?.isTabletPortrait);
  const useMobileSheets = isPhone || isTabletPortrait;
  const [mobilePbSheetOpen, setMobilePbSheetOpen] = useState(false);

  const showPreview = !isPhone && splitPreview && !isFullscreen;
  const showPhonePreviewOnly = isPhone && splitPreview && !isFullscreen;
  const showAnnotations = !useMobileSheets && !revisionMode && (isFullscreen || !rightSidebarCollapsed);
  const typoKey = JSON.stringify(settings.typography ?? {});
  const openAnnotationCount = useMemo(
    () => doc.annotations.filter((a) => a.status === 'open').length,
    [doc.annotations],
  );
  const undoKeyLabel = formatShortcut('Mod+Z', deviceEnv?.os ?? 'windows');
  const redoKeyLabel = formatShortcut('Mod+Shift+Z', deviceEnv?.os ?? 'windows');

  const handleQuickInsert = useCallback(
    (snippet: string, wrapPair?: [string, string]) => {
      if (doc.isSealed) return;
      if (wrapPair && selectionInfo && selectionInfo.selectedText.trim()) {
        documentEditorRef.current?.insertAtCursor(
          `${wrapPair[0]}${selectionInfo.selectedText}${wrapPair[1]}`,
        );
      } else {
        documentEditorRef.current?.insertAtCursor(snippet);
      }
      documentEditorRef.current?.focus();
    },
    [doc.isSealed, selectionInfo],
  );

  const handleQuickFormat = useCallback(
    (commandId: QuickFormatCommandId, options?: QuickFormatOptions) => {
      if (doc.isSealed) return;
      if (revisionMode && editingParaStart !== null) {
        const ta =
          paraTextareaMapRef.current.get(editingParaStart) ??
          activeParaTextareaRef.current;
        if (ta) {
          const from = ta.selectionStart ?? ta.value.length;
          const to = ta.selectionEnd ?? from;
          const res = applyQuickFormatEdit(
            ta.value,
            from,
            to,
            commandId,
            activeFormat,
            options,
          );
          const pStart = editingParaStart;
          const pEnd = pStart + ta.value.length;
          const nextFull =
            currentText.slice(0, pStart) + res.text + currentText.slice(pEnd);
          if (paraSessionRef.current && paraSessionRef.current.paraStart === pStart) {
            paraSessionRef.current.dirty =
              res.text !== paraSessionRef.current.originalParaText;
            paraSessionRef.current.latestParaText = res.text;
          }
          onTextChange(nextFull);
          requestAnimationFrame(() => {
            ta.focus();
            ta.setSelectionRange(res.selectionStart, res.selectionEnd);
          });
          return;
        }
      }
      documentEditorRef.current?.applyQuickFormat(commandId, activeFormat, options);
    },
    [
      doc.isSealed,
      revisionMode,
      editingParaStart,
      activeFormat,
      currentText,
      onTextChange,
    ],
  );

  const isLandscapeSplit =
    splitLayoutOverride === 'left-right'
      ? true
      : splitLayoutOverride === 'top-bottom'
        ? false
        : (deviceEnv?.isTabletLandscape ?? false);

  useEffect(() => {
    if (!splitLayoutMenu) return;
    const onPointerDown = (e: PointerEvent) => {
      if (splitLayoutMenuRef.current?.contains(e.target as Node)) return;
      setSplitLayoutMenu(null);
    };
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setSplitLayoutMenu(null);
    };
    window.addEventListener('pointerdown', onPointerDown, true);
    window.addEventListener('keydown', onKeyDown);
    return () => {
      window.removeEventListener('pointerdown', onPointerDown, true);
      window.removeEventListener('keydown', onKeyDown);
    };
  }, [splitLayoutMenu]);

  useEffect(() => {
    if (!revisionMode) setSplitLayoutMenu(null);
  }, [revisionMode]);
  const hideRevisionPane = shouldHideRevisionPaneForKeyboard({
    revisionMode,
    isLandscapeSplit,
    keyboardOpen,
    keyboardFocusZone,
  });
  const effectiveSplitRatio = useMemo(() => {
    if (!revisionMode || isLandscapeSplit || !keyboardOpen) return splitRatio;
    if (keyboardFocusZone === 'original') return Math.max(splitRatio, 0.72);
    if (keyboardFocusZone === 'revision') return Math.min(splitRatio, 0.28);
    return splitRatio;
  }, [revisionMode, isLandscapeSplit, keyboardOpen, keyboardFocusZone, splitRatio]);

  // Extract only paragraphs that contain annotations/revisions for Revision Mode
  const annotatedParagraphs = useMemo(() => {
    if (!revisionMode) return [];
    const anns = doc.annotations
      .filter((a) => a.status === 'open' || a.status === 'resolved' || a.status === 'accepted' || a.status === 'rejected')
      .slice()
      .sort((a, b) => a.anchorStart - b.anchorStart);
    if (anns.length === 0) return [];

    const paragraphs: Array<{ start: number; end: number; text: string }> = [];
    const lines = currentText.split('\n');
    let offset = 0;
    let blockStart = -1;
    let blockLines: string[] = [];
    for (const line of lines) {
      const lineStart = offset;
      const lineEnd = offset + line.length;
      if (line.trim().length > 0) {
        if (blockStart === -1) blockStart = lineStart;
        blockLines.push(line);
      } else if (blockStart !== -1) {
        paragraphs.push({
          start: blockStart,
          end: lineStart - 1,
          text: blockLines.join('\n'),
        });
        blockStart = -1;
        blockLines = [];
      }
      offset = lineEnd + 1;
    }
    if (blockStart !== -1) {
      paragraphs.push({
        start: blockStart,
        end: currentText.length,
        text: blockLines.join('\n'),
      });
    }

    return paragraphs
      .map((p) => ({
        ...p,
        anns: anns.filter((a) => a.anchorEnd >= p.start && a.anchorStart <= p.end),
      }))
      .filter((p) => p.anns.length > 0);
  }, [revisionMode, doc.annotations, currentText]);

  const scrollRevisionParaToAnn = useCallback((id: string) => {
    const container = revisionParaScrollRef.current;
    if (!container) return;
    const el = container.querySelector(`[data-ann-id="${id}"]`) as HTMLElement | null;
    el?.scrollIntoView({ behavior: 'smooth', block: 'center' });
  }, []);

  const scrollRevisionParaToPos = useCallback((pos: number) => {
    const container = revisionParaScrollRef.current;
    if (!container) return;
    const blocks = Array.from(container.querySelectorAll('[data-para-start]')) as HTMLElement[];
    if (blocks.length === 0) return;
    let best = blocks[0];
    let bestDist = Infinity;
    for (const blk of blocks) {
      const pStart = Number(blk.getAttribute('data-para-start') ?? 0);
      const dist = Math.abs(pStart - pos);
      if (dist < bestDist) {
        bestDist = dist;
        best = blk;
      }
    }
    best.scrollIntoView({ behavior: 'smooth', block: 'center' });
  }, []);

  const lpRevTimerRef = useRef<number | null>(null);
  const lpRevStartRef = useRef<{ x: number; y: number } | null>(null);
  const clearRevLp = () => {
    if (lpRevTimerRef.current !== null) {
      window.clearTimeout(lpRevTimerRef.current);
      lpRevTimerRef.current = null;
    }
  };

  useEffect(() => {
    if (!longPressMenu) {
      setCapsuleFormatOpen(false);
      setCapsulePinned(false);
      setCapsuleHovered(false);
      return;
    }
    const onDocDown = (e: PointerEvent) => {
      if (capsulePinned) return;
      const target = e.target as HTMLElement | null;
      if (
        target?.closest('.arc-longpress-capsule') ||
        target?.closest('.arc-capsule-format-popover')
      ) {
        return;
      }
      setLongPressMenu(null);
    };
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        e.preventDefault();
        setLongPressMenu(null);
        return;
      }
      if (
        capsuleHovered &&
        (e.key === 'p' || e.key === 'P') &&
        !e.ctrlKey &&
        !e.metaKey &&
        !e.altKey
      ) {
        e.preventDefault();
        e.stopPropagation();
        setCapsulePinned((prev) => !prev);
      }
    };
    document.addEventListener('pointerdown', onDocDown);
    window.addEventListener('keydown', onKeyDown, true);
    return () => {
      document.removeEventListener('pointerdown', onDocDown);
      window.removeEventListener('keydown', onKeyDown, true);
    };
  }, [longPressMenu, capsulePinned, capsuleHovered]);

  useLayoutEffect(() => {
    if (!longPressMenu) {
      setCapsuleLayout(null);
      return;
    }
    const measure = () => {
      const vw = typeof window !== 'undefined' ? window.innerWidth : 800;
      const vh = typeof window !== 'undefined' ? window.innerHeight : 800;
      const margin = 12;
      const topSafe = 56;

      const capEl = longPressCapsuleRef.current;
      const capW = Math.min(
        vw - margin * 2,
        capEl && capEl.offsetWidth > 0
          ? capEl.offsetWidth
          : longPressMenu.hasSelection
            ? 480
            : 280,
      );
      const capH = capEl && capEl.offsetHeight > 0 ? capEl.offsetHeight : 44;

      const maxLeft = Math.max(margin, vw - capW - margin);
      const left = Math.max(margin, Math.min(maxLeft, longPressMenu.x - capW / 2));

      const preferTop = longPressMenu.y - capH - 10;
      const rawTop = preferTop >= topSafe ? preferTop : longPressMenu.y + 12;
      const maxTop = Math.max(topSafe, vh - capH - margin);
      const top = Math.max(topSafe, Math.min(maxTop, rawTop));

      const popEl = capsulePopoverRef.current;
      const popW = Math.min(
        vw - margin * 2,
        popEl && popEl.offsetWidth > 0 ? popEl.offsetWidth : Math.min(390, vw - margin * 2),
      );
      const popH = popEl && popEl.scrollHeight > 0 ? popEl.scrollHeight : 280;

      const capCenterX = left + capW / 2;
      const maxPopLeft = Math.max(margin, vw - popW - margin);
      const popAbsLeft = Math.max(margin, Math.min(maxPopLeft, capCenterX - popW / 2));
      const popoverLeft = popAbsLeft - left;

      const spaceAbove = Math.max(0, top - margin - 8);
      const spaceBelow = Math.max(0, vh - margin - (top + capH + 8));
      const placement: 'top' | 'bottom' =
        spaceAbove >= popH
          ? 'top'
          : spaceBelow >= popH
            ? 'bottom'
            : spaceAbove >= spaceBelow
              ? 'top'
              : 'bottom';
      const popoverMaxHeight = Math.max(
        120,
        Math.floor(placement === 'top' ? spaceAbove : spaceBelow),
      );

      setCapsuleLayout((prev) => {
        if (
          prev &&
          Math.abs(prev.left - left) < 0.5 &&
          Math.abs(prev.top - top) < 0.5 &&
          Math.abs(prev.popoverLeft - popoverLeft) < 0.5 &&
          Math.abs(prev.popoverMaxHeight - popoverMaxHeight) < 0.5 &&
          prev.placement === placement
        ) {
          return prev;
        }
        return { left, top, popoverLeft, popoverMaxHeight, placement };
      });
    };

    measure();
    const raf = requestAnimationFrame(measure);
    let ro: ResizeObserver | null = null;
    if (typeof ResizeObserver !== 'undefined') {
      ro = new ResizeObserver(measure);
      if (longPressCapsuleRef.current) ro.observe(longPressCapsuleRef.current);
      if (capsulePopoverRef.current) ro.observe(capsulePopoverRef.current);
    }
    window.addEventListener('resize', measure);
    return () => {
      cancelAnimationFrame(raf);
      ro?.disconnect();
      window.removeEventListener('resize', measure);
    };
  }, [longPressMenu, capsuleFormatOpen, doc.isSealed]);

  useEffect(() => {
    document.addEventListener('selectionchange', clearRevLp);
    return () => document.removeEventListener('selectionchange', clearRevLp);
  }, []);

  const getCharOffsetAtPoint = useCallback(
    (container: HTMLElement | null, clientX: number, clientY: number, fallbackLength: number): number => {
      if (!container) return fallbackLength;
      try {
        let rangeNode: Node | null = null;
        let rangeOffset = 0;
        const ownerDoc = container.ownerDocument as Document & {
          caretPositionFromPoint?: (x: number, y: number) => { offsetNode: Node; offset: number } | null;
          caretRangeFromPoint?: (x: number, y: number) => Range | null;
        };
        if (typeof ownerDoc.caretPositionFromPoint === 'function') {
          const pos = ownerDoc.caretPositionFromPoint(clientX, clientY);
          if (pos) {
            rangeNode = pos.offsetNode;
            rangeOffset = pos.offset;
          }
        } else if (typeof ownerDoc.caretRangeFromPoint === 'function') {
          const range = ownerDoc.caretRangeFromPoint(clientX, clientY);
          if (range) {
            rangeNode = range.startContainer;
            rangeOffset = range.startOffset;
          }
        }
        if (!rangeNode || !container.contains(rangeNode)) return fallbackLength;

        const walker = ownerDoc.createTreeWalker(container, NodeFilter.SHOW_TEXT);
        let total = 0;
        let node = walker.nextNode();
        while (node) {
          const raw = node.textContent ?? '';
          const textLen = raw.replace(/\u200B/g, '').length;
          if (node === rangeNode) {
            return Math.max(0, Math.min(fallbackLength, total + Math.min(textLen, rangeOffset)));
          }
          total += textLen;
          node = walker.nextNode();
        }
        if (rangeNode.nodeType === Node.ELEMENT_NODE) {
          return Math.max(0, Math.min(fallbackLength, total));
        }
      } catch {
        // ignore browser caret API edge cases
      }
      return fallbackLength;
    },
    [],
  );

  const measureMirrorCaretRect = useCallback(
    (mirrorEl: HTMLElement, charOffset: number): { left: number; top: number; height: number } | null => {
      try {
        const ownerDoc = mirrorEl.ownerDocument;
        const computed = window.getComputedStyle(mirrorEl);
        const parsedLineH = parseFloat(computed.lineHeight);
        const parsedFontSize = parseFloat(computed.fontSize);
        const fallbackHeight =
          Number.isFinite(parsedLineH) && parsedLineH >= 10
            ? parsedLineH
            : Number.isFinite(parsedFontSize) && parsedFontSize >= 10
              ? parsedFontSize * 1.6
              : 22;

        const walker = ownerDoc.createTreeWalker(mirrorEl, NodeFilter.SHOW_TEXT);
        let remaining = Math.max(0, charOffset);
        let targetNode: Text | null = null;
        let targetOffset = 0;
        let lastRealNode: Text | null = null;
        let lastRealOffset = 0;

        let node = walker.nextNode() as Text | null;
        while (node) {
          const raw = node.textContent ?? '';
          const cleanLen = raw.replace(/\u200B/g, '').length;
          if (cleanLen > 0) {
            lastRealNode = node;
            lastRealOffset = raw.length;
            if (remaining <= cleanLen) {
              targetNode = node;
              let seen = 0;
              let idx = 0;
              while (idx < raw.length && seen < remaining) {
                if (raw[idx] !== '\u200B') seen += 1;
                idx += 1;
              }
              targetOffset = idx;
              break;
            }
            remaining -= cleanLen;
          }
          node = walker.nextNode() as Text | null;
        }

        if (!targetNode && lastRealNode) {
          targetNode = lastRealNode;
          targetOffset = lastRealOffset;
        }

        if (targetNode) {
          const range = ownerDoc.createRange();
          range.setStart(targetNode, targetOffset);
          range.collapse(true);
          const rects = range.getClientRects();
          const rect = rects[0] ?? range.getBoundingClientRect();
          if (rect && rect.height > 0) {
            return {
              left: rect.left,
              top: rect.top,
              height: Math.max(12, rect.height),
            };
          }
          if (targetOffset > 0) {
            const prevRange = ownerDoc.createRange();
            prevRange.setStart(targetNode, targetOffset - 1);
            prevRange.setEnd(targetNode, targetOffset);
            const prevRect = prevRange.getClientRects()[0] ?? prevRange.getBoundingClientRect();
            if (prevRect && prevRect.height > 0) {
              const ch = targetNode.textContent?.[targetOffset - 1];
              if (ch === '\n') {
                const mirrorRect = mirrorEl.getBoundingClientRect();
                return {
                  left: mirrorRect.left,
                  top: prevRect.bottom,
                  height: Math.max(12, prevRect.height),
                };
              }
              return {
                left: prevRect.right,
                top: prevRect.top,
                height: Math.max(12, prevRect.height),
              };
            }
          }
        }

        const mirrorRect = mirrorEl.getBoundingClientRect();
        if (mirrorRect.width > 0) {
          return {
            left: mirrorRect.left,
            top: mirrorRect.top,
            height: fallbackHeight,
          };
        }
      } catch {
        // ignore range measurement failures
      }
      return null;
    },
    [],
  );

  const fakeCursorElRef = useRef<HTMLDivElement | null>(null);
  const freeCursorRafRef = useRef<number | null>(null);
  const startParaEditRef = useRef<
    ((
      p: (typeof annotatedParagraphs)[number],
      cursorOffset?: number,
      annIdHint?: string,
    ) => void) | null
  >(null);
  const triggerDirtyParaConfirmRef = useRef<((exitRevisionAfter?: boolean) => boolean) | null>(null);
  const freeCursorSessionRef = useRef<{
    mode: 'normal' | 'revision';
    x: number;
    y: number;
    height: number;
    bounds: FreeCursorBounds;
    didMove: boolean;
    didScroll: boolean;
    hadSelection: boolean;
    focusPos: number;
    anchorPos: number;
    selectionDirection?: 'forward' | 'backward' | 'none';
    scrollEl: HTMLElement | null;
    pendingAbsDx: number;
    smoothedAbsVx: number;
    lastScrollFrameTs: number | null;
    lastScrollDir: -1 | 0 | 1;
    scrollRemainder: number;
    textareaEl?: HTMLTextAreaElement | null;
    mirrorEl?: HTMLElement | null;
    originParaStart?: number;
  } | null>(null);

  const flushFakeCursorTransform = useCallback(() => {
    const el = fakeCursorElRef.current;
    const sess = freeCursorSessionRef.current;
    if (!el || !sess) return;
    el.style.height = `${Math.max(14, Math.round(sess.height))}px`;
    el.style.transform = `translate3d(${(sess.x - 1.5).toFixed(2)}px, ${sess.y.toFixed(2)}px, 0)`;
    if (el.style.display !== 'block') {
      el.style.display = 'block';
    }
  }, []);

  const stepFreeCursorFrame = useCallback(
    (now: number) => {
      freeCursorRafRef.current = null;
      const sess = freeCursorSessionRef.current;
      if (!sess) return;

      flushFakeCursorTransform();

      const edge = detectFreeCursorEdgeZone(sess.y, sess.height, sess.bounds);
      const scrollEl = sess.scrollEl;
      if (edge.direction === 0 || !scrollEl) {
        sess.smoothedAbsVx = 0;
        sess.pendingAbsDx = 0;
        sess.lastScrollFrameTs = null;
        sess.lastScrollDir = 0;
        sess.scrollRemainder = 0;
        return;
      }

      const maxScroll = Math.max(0, scrollEl.scrollHeight - scrollEl.clientHeight);
      const curScroll = scrollEl.scrollTop;
      if (
        (edge.direction < 0 && curScroll <= 0) ||
        (edge.direction > 0 && curScroll >= maxScroll)
      ) {
        sess.smoothedAbsVx = 0;
        sess.pendingAbsDx = 0;
        sess.lastScrollFrameTs = null;
        sess.lastScrollDir = 0;
        sess.scrollRemainder = 0;
        return;
      }

      const dt =
        sess.lastScrollFrameTs === null
          ? 1 / 60
          : Math.min(0.05, Math.max(0.001, (now - sess.lastScrollFrameTs) / 1000));
      sess.lastScrollFrameTs = now;

      const maxScrollSpeed = normalizeFreeCursorMaxScrollSpeed(settings.freeCursorMaxScrollSpeed);
      const rawAbsVx = sess.pendingAbsDx / dt;
      sess.pendingAbsDx = 0;
      sess.smoothedAbsVx = smoothFreeCursorHorizontalSpeed(sess.smoothedAbsVx, rawAbsVx, dt, {
        maxScrollSpeed,
      });

      const vel = computeFreeCursorAutoScrollSpeed({
        cursorY: sess.y,
        caretHeight: sess.height,
        bounds: sess.bounds,
        smoothedAbsVx: sess.smoothedAbsVx,
        config: { maxScrollSpeed },
      });

      if (sess.lastScrollDir !== vel.direction) {
        sess.scrollRemainder = 0;
        sess.lastScrollDir = vel.direction;
      }

      const step = computeFreeCursorScrollStep({
        currentScrollOffset: curScroll + sess.scrollRemainder,
        minScrollOffset: 0,
        maxScrollOffset: maxScroll,
        signedSpeed: vel.signedSpeed,
        dtSeconds: dt,
      });

      scrollEl.scrollTop = step.nextScrollOffset;
      const actual = scrollEl.scrollTop;
      if (Math.abs(actual - curScroll) > 0.01) {
        sess.didScroll = true;
        sess.didMove = true;
      }

      if (step.reachedBoundary || Math.abs(step.delta) < 0.0001) {
        sess.scrollRemainder = 0;
        sess.smoothedAbsVx = 0;
        sess.lastScrollFrameTs = null;
        return;
      }

      sess.scrollRemainder = Math.max(-2, Math.min(2, step.nextScrollOffset - actual));
      freeCursorRafRef.current = requestAnimationFrame(stepFreeCursorFrame);
    },
    [flushFakeCursorTransform, settings.freeCursorMaxScrollSpeed],
  );

  const scheduleFreeCursorFrame = useCallback(() => {
    if (freeCursorRafRef.current === null) {
      freeCursorRafRef.current = requestAnimationFrame(stepFreeCursorFrame);
    }
  }, [stepFreeCursorFrame]);

  const resolveRevisionOffsetAtPoint = useCallback(
    (
      mirror: HTMLElement,
      ta: HTMLTextAreaElement,
      clientX: number,
      clientY: number,
    ): number => {
      const mirrorRect = mirror.getBoundingClientRect();
      const clampedX =
        mirrorRect.width > 2
          ? Math.max(mirrorRect.left + 1, Math.min(mirrorRect.right - 1, clientX))
          : clientX;
      const clampedY =
        mirrorRect.height > 2
          ? Math.max(mirrorRect.top + 1, Math.min(mirrorRect.bottom - 1, clientY))
          : clientY;

      const prevTaPointerEvents = ta.style.pointerEvents;
      const prevMirrorPointerEvents = mirror.style.pointerEvents;
      const prevMirrorUserSelect = mirror.style.userSelect;
      try {
        ta.style.pointerEvents = 'none';
        mirror.style.pointerEvents = 'auto';
        mirror.style.userSelect = 'text';
        return getCharOffsetAtPoint(mirror, clampedX, clampedY, ta.value.length);
      } finally {
        ta.style.pointerEvents = prevTaPointerEvents;
        mirror.style.pointerEvents = prevMirrorPointerEvents;
        mirror.style.userSelect = prevMirrorUserSelect;
      }
    },
    [getCharOffsetAtPoint],
  );

  const handleFreeCursorStart = useCallback((): boolean => {
    const quickBarEl = workspaceRef.current?.querySelector(
      '[data-tour="mobile-format-bar"]',
    ) as HTMLElement | null;
    const quickBarTop = quickBarEl?.getBoundingClientRect().top;
    const visibleBottomLimit =
      typeof quickBarTop === 'number' && quickBarTop > 0 ? quickBarTop - 2 : undefined;

    const notifyNoCaret = () => {
      onHaptic?.('light');
      onNotify(
        settings.locale === 'zh-CN'
          ? FREE_CURSOR_NO_CARET_TOAST_ZH
          : FREE_CURSOR_NO_CARET_TOAST_EN,
      );
    };

    if (revisionMode) {
      if (doc.isSealed || editingParaStart === null) {
        notifyNoCaret();
        return false;
      }
      const ta = paraTextareaMapRef.current.get(editingParaStart) ?? activeParaTextareaRef.current;
      const mirror = paraMirrorMapRef.current.get(editingParaStart) ?? null;
      const scrollEl = revisionParaScrollRef.current;
      if (!ta || !mirror || !scrollEl || document.activeElement !== ta) {
        notifyNoCaret();
        return false;
      }
      const selStart = ta.selectionStart ?? 0;
      const selEnd = ta.selectionEnd ?? selStart;
      const selDir = ta.selectionDirection ?? 'none';
      const hadSelection = selStart !== selEnd;
      const focusPos = selDir === 'backward' ? selStart : selEnd;
      const anchorPos = selDir === 'backward' ? selEnd : selStart;
      const caretRect = measureMirrorCaretRect(mirror, focusPos);
      if (!caretRect) {
        notifyNoCaret();
        return false;
      }
      const scrollRect = scrollEl.getBoundingClientRect();
      const mirrorRect = mirror.getBoundingClientRect();
      const vvBottom =
        typeof window !== 'undefined'
          ? window.visualViewport
            ? window.visualViewport.offsetTop + window.visualViewport.height
            : window.innerHeight
          : scrollRect.bottom;
      const bounds: FreeCursorBounds = {
        left: Math.max(scrollRect.left, mirrorRect.left),
        right: Math.min(scrollRect.right, mirrorRect.right),
        top: scrollRect.top,
        bottom: Math.min(scrollRect.bottom, vvBottom, visibleBottomLimit ?? Infinity),
      };
      if (!isCaretVisibleInBounds(caretRect.top, caretRect.top + caretRect.height, bounds)) {
        notifyNoCaret();
        return false;
      }
      const clamped = clampFreeCursorPoint(
        { x: caretRect.left, y: caretRect.top },
        bounds,
        caretRect.height,
      );
      ta.classList.add('arc-free-cursor-dragging');
      freeCursorSessionRef.current = {
        mode: 'revision',
        x: clamped.x,
        y: clamped.y,
        height: caretRect.height,
        bounds,
        didMove: false,
        didScroll: false,
        hadSelection,
        focusPos,
        anchorPos,
        selectionDirection: selDir,
        scrollEl,
        pendingAbsDx: 0,
        smoothedAbsVx: 0,
        lastScrollFrameTs: null,
        lastScrollDir: 0,
        scrollRemainder: 0,
        textareaEl: ta,
        mirrorEl: mirror,
        originParaStart: editingParaStart,
      };
      flushFakeCursorTransform();
      return true;
    }

    const snap = documentEditorRef.current?.getFreeCursorSnapshot(visibleBottomLimit) ?? null;
    if (!snap) {
      notifyNoCaret();
      return false;
    }
    documentEditorRef.current?.setFreeCursorHidden(true);
    freeCursorSessionRef.current = {
      mode: 'normal',
      x: snap.x,
      y: snap.y,
      height: snap.height,
      bounds: snap.bounds,
      didMove: false,
      didScroll: false,
      hadSelection: snap.hadSelection,
      focusPos: snap.focusPos,
      anchorPos: snap.anchorPos ?? snap.focusPos,
      scrollEl: editorScrollRef.current,
      pendingAbsDx: 0,
      smoothedAbsVx: 0,
      lastScrollFrameTs: null,
      lastScrollDir: 0,
      scrollRemainder: 0,
    };
    flushFakeCursorTransform();
    return true;
  }, [
    revisionMode,
    doc.isSealed,
    editingParaStart,
    settings.locale,
    onHaptic,
    onNotify,
    measureMirrorCaretRect,
    flushFakeCursorTransform,
  ]);

  const handleFreeCursorMove = useCallback(
    (dx: number, dy: number) => {
      const sess = freeCursorSessionRef.current;
      if (!sess) return;
      sess.pendingAbsDx += Math.abs(dx);
      const next = applyFreeCursorDelta(
        { x: sess.x, y: sess.y },
        dx,
        dy,
        sess.bounds,
        sess.height,
      );
      sess.x = next.x;
      sess.y = next.y;
      if (Math.abs(dx) > 0.1 || Math.abs(dy) > 0.1) {
        sess.didMove = true;
      }
      scheduleFreeCursorFrame();
    },
    [scheduleFreeCursorFrame],
  );

  const handleFreeCursorEnd = useCallback(
    (cancelled: boolean) => {
      if (freeCursorRafRef.current !== null) {
        cancelAnimationFrame(freeCursorRafRef.current);
        freeCursorRafRef.current = null;
      }
      if (fakeCursorElRef.current) {
        fakeCursorElRef.current.style.display = 'none';
      }
      const sess = freeCursorSessionRef.current;
      freeCursorSessionRef.current = null;
      if (!sess) return;

      if (sess.mode === 'revision') {
        const ta = sess.textareaEl;
        const mirror = sess.mirrorEl;
        ta?.classList.remove('arc-free-cursor-dragging');
        if (ta && ta.isConnected) {
          if (cancelled) {
            const minSel = Math.max(0, Math.min(ta.value.length, Math.min(sess.anchorPos, sess.focusPos)));
            const maxSel = Math.max(minSel, Math.min(ta.value.length, Math.max(sess.anchorPos, sess.focusPos)));
            if (ta.selectionStart !== minSel || ta.selectionEnd !== maxSel) {
              ta.setSelectionRange(minSel, maxSel, sess.selectionDirection ?? 'none');
            }
          } else {
            const dropY = sess.y + sess.height * 0.5;
            if ((sess.didMove || sess.didScroll) && sess.originParaStart !== undefined) {
              const paraRects = annotatedParagraphs
                .map((p) => {
                  const m = paraMirrorMapRef.current.get(p.start);
                  if (!m) return null;
                  const rect = m.getBoundingClientRect();
                  return { paraStart: p.start, top: rect.top, bottom: rect.bottom };
                })
                .filter((item): item is { paraStart: number; top: number; bottom: number } => item !== null);
              const hitParaStart = resolveFreeCursorParagraphStart(paraRects, dropY);
              if (hitParaStart !== null && hitParaStart !== sess.originParaStart) {
                const targetPara = annotatedParagraphs.find((p) => p.start === hitParaStart);
                const targetMirror = paraMirrorMapRef.current.get(hitParaStart);
                const targetTa = paraTextareaMapRef.current.get(hitParaStart);
                if (targetPara && targetMirror && targetTa) {
                  const isCurrentDirty = Boolean(
                    paraSessionRef.current &&
                      paraSessionRef.current.paraStart === sess.originParaStart &&
                      paraSessionRef.current.dirty,
                  );
                  if (isCurrentDirty) {
                    triggerDirtyParaConfirmRef.current?.(false);
                    return;
                  }
                  const targetOffset = resolveRevisionOffsetAtPoint(
                    targetMirror,
                    targetTa,
                    sess.x,
                    dropY,
                  );
                  suppressBlurConfirmRef.current = true;
                  startParaEditRef.current?.(targetPara, targetOffset);
                  window.setTimeout(() => {
                    suppressBlurConfirmRef.current = false;
                  }, 60);
                  onHaptic?.('selection');
                  return;
                }
              }
            }
            if (mirror) {
              const targetOffset =
                sess.didMove || sess.didScroll
                  ? resolveRevisionOffsetAtPoint(mirror, ta, sess.x, dropY)
                  : sess.focusPos;
              if (sess.didMove || sess.didScroll || sess.hadSelection) {
                const clampedOffset = Math.max(0, Math.min(ta.value.length, targetOffset));
                ta.setSelectionRange(clampedOffset, clampedOffset);
              }
              if (document.activeElement !== ta) {
                ta.focus({ preventScroll: true });
              }
              onHaptic?.('selection');
            }
          }
        }
        return;
      }

      documentEditorRef.current?.setFreeCursorHidden(false);
      if (cancelled) {
        documentEditorRef.current?.restoreFreeCursorSelection(sess.anchorPos, sess.focusPos);
      } else {
        if (sess.didMove || sess.didScroll) {
          documentEditorRef.current?.commitFreeCursorAtClientPoint(
            sess.x,
            sess.y + sess.height * 0.5,
            sess.focusPos,
          );
        } else if (sess.hadSelection) {
          documentEditorRef.current?.collapseFreeCursorToPos(sess.focusPos);
        }
        onHaptic?.('selection');
      }
    },
    [annotatedParagraphs, onHaptic, resolveRevisionOffsetAtPoint],
  );

  useEffect(() => {
    return () => {
      if (freeCursorSessionRef.current) {
        handleFreeCursorEnd(true);
      }
    };
  }, [doc.id, activeFormat, revisionMode, handleFreeCursorEnd]);

  const focusParaEditor = useCallback((paraStart: number, cursorOffset?: number) => {
    setEditingParaStart(paraStart);
    setKeyboardFocusZone('original');
    const ta = paraTextareaMapRef.current.get(paraStart) ?? activeParaTextareaRef.current;
    if (ta) {
      ta.readOnly = false;
      ta.tabIndex = 0;
      ta.focus({ preventScroll: true });
      if (typeof cursorOffset === 'number') {
        const clamped = Math.max(0, Math.min(ta.value.length, cursorOffset));
        ta.setSelectionRange(clamped, clamped);
      }
      ta.scrollTop = 0;
      return;
    }
    window.setTimeout(() => {
      const delayedTa = paraTextareaMapRef.current.get(paraStart) ?? activeParaTextareaRef.current;
      if (!delayedTa) return;
      delayedTa.focus({ preventScroll: true });
      if (typeof cursorOffset === 'number') {
        const clamped = Math.max(0, Math.min(delayedTa.value.length, cursorOffset));
        delayedTa.setSelectionRange(clamped, clamped);
      }
      delayedTa.scrollTop = 0;
    }, 30);
  }, []);

  const buildParaConfirmState = useCallback(
    (
      sess: NonNullable<typeof paraSessionRef.current>,
      nextAnnId?: string,
      exitRevisionAfter = false,
    ) => {
      const defaultSticker = allStickers[0] ?? DEFAULT_REVISION_STICKERS[0];
      return {
        paraStart: sess.paraStart,
        annId: sess.annId,
        originalFullText: sess.originalFullText,
        originalParaText: sess.originalParaText,
        latestParaText: sess.latestParaText,
        step: 'confirm' as const,
        revertConfirm: false,
        pickedStickerId: defaultSticker.id,
        pickerTab: getStickerCategory(defaultSticker),
        textOverlay: createDefaultStickerTextStyle(
          defaultSticker,
          sess.latestParaText.trim().slice(0, 18),
        ),
        showTextCustomizer: true,
        userTouchedColor: false,
        nextAnnId,
        exitRevisionAfter,
      };
    },
    [allStickers],
  );

  const triggerDirtyParaConfirm = useCallback(
    (exitRevisionAfter = false): boolean => {
      if (pendingParaConfirm) return true;
      const sess = paraSessionRef.current;
      if (!sess || !sess.dirty) return false;
      suppressBlurConfirmRef.current = true;
      activeParaTextareaRef.current?.blur();
      setEditingParaStart(null);
      onHaptic?.('warning');
      setPendingParaConfirm((prev) => prev ?? buildParaConfirmState(sess, undefined, exitRevisionAfter));
      window.setTimeout(() => {
        suppressBlurConfirmRef.current = false;
      }, 60);
      return true;
    },
    [pendingParaConfirm, buildParaConfirmState, onHaptic],
  );
  triggerDirtyParaConfirmRef.current = triggerDirtyParaConfirm;

  useEffect(() => {
    if (!onExitRevisionGuardRef) return;
    onExitRevisionGuardRef.current = () => triggerDirtyParaConfirm(true);
    return () => {
      onExitRevisionGuardRef.current = null;
    };
  }, [onExitRevisionGuardRef, triggerDirtyParaConfirm]);

  useEffect(() => {
    const wasOpen = prevKeyboardOpenRef.current;
    prevKeyboardOpenRef.current = keyboardOpen;
    if (
      wasOpen &&
      !keyboardOpen &&
      revisionMode &&
      editingParaStart !== null &&
      paraSessionRef.current?.dirty &&
      !pendingParaConfirm
    ) {
      const timer = window.setTimeout(() => {
        if (revisionMode && paraSessionRef.current?.dirty && !pendingParaConfirm) {
          triggerDirtyParaConfirm(false);
        }
      }, 80);
      return () => window.clearTimeout(timer);
    }
  }, [keyboardOpen, revisionMode, editingParaStart, pendingParaConfirm, triggerDirtyParaConfirm]);

  useEffect(() => {
    if (!revisionMode && !pendingParaConfirm && !longPressMenu && !mobilePbSheetOpen) return;
    return registerBackHandler(() => {
      if (pendingParaConfirm) {
        if (pendingParaConfirm.step === 'pick-sticker') {
          setPendingParaConfirm((prev) => (prev ? { ...prev, step: 'confirm' } : null));
          return true;
        }
        if (pendingParaConfirm.revertConfirm) {
          setPendingParaConfirm((prev) => (prev ? { ...prev, revertConfirm: false } : null));
          return true;
        }
        const pStart = pendingParaConfirm.paraStart;
        setPendingParaConfirm(null);
        focusParaEditor(pStart);
        return true;
      }
      if (revisionMode && paraSessionRef.current?.dirty) {
        return triggerDirtyParaConfirm(false);
      }
      if (revisionMode && editingParaStart !== null) {
        activeParaTextareaRef.current?.blur();
        setEditingParaStart(null);
        paraSessionRef.current = null;
        return true;
      }
      if (longPressMenu) {
        setLongPressMenu(null);
        return true;
      }
      if (mobilePbSheetOpen) {
        setMobilePbSheetOpen(false);
        return true;
      }
      return false;
    }, 50);
  }, [
    revisionMode,
    pendingParaConfirm,
    editingParaStart,
    longPressMenu,
    mobilePbSheetOpen,
    focusParaEditor,
    triggerDirtyParaConfirm,
  ]);

  const handleRevisionSelectNote = useCallback(
    (nextId: string) => {
      const sess = paraSessionRef.current;
      if (sess && sess.dirty && !pendingParaConfirm) {
        setPendingParaConfirm(buildParaConfirmState(sess, nextId));
        return;
      }
      setSelectedId(nextId);
    },
    [pendingParaConfirm, buildParaConfirmState],
  );

  const handleRevisionApplyAiSuggestion = useCallback(
    (annId: string, rewrite: string) => {
      const targetAnn = doc.annotations.find((a) => a.id === annId);
      const targetPara = annotatedParagraphs.find((p) =>
        p.anns.some((a) => a.id === annId),
      );
      const existingSess =
        paraSessionRef.current &&
        targetPara &&
        paraSessionRef.current.paraStart === targetPara.start
          ? paraSessionRef.current
          : null;

      const originalFullText = existingSess
        ? existingSess.originalFullText
        : currentText;
      const originalParaText = existingSess
        ? existingSess.originalParaText
        : (targetPara?.text ??
          (targetAnn
            ? extractParagraphAtOffset(currentText, targetAnn.anchorStart).text
            : currentText));

      const mutated = applyAnnotationTextReplacement({
        text: currentText,
        annotations: doc.annotations,
        targetId: annId,
        replacementText: rewrite,
        newStatus: 'resolved',
      });
      const updatedAnn = mutated.annotations.find((a) => a.id === annId);
      const updatedPara = extractParagraphAtOffset(
        mutated.text,
        updatedAnn?.anchorStart ?? targetPara?.start ?? 0,
      );

      onApplyAiSuggestion(annId, rewrite);

      if (mutated.text === originalFullText) {
        return;
      }

      const nextSess = {
        paraStart: updatedPara.start,
        annId,
        originalFullText,
        originalParaText,
        latestParaText: updatedPara.text,
        dirty: true,
      };
      paraSessionRef.current = nextSess;

      const isParaFocused =
        editingParaStart === updatedPara.start &&
        typeof document !== 'undefined' &&
        document.activeElement === activeParaTextareaRef.current;

      if (!isParaFocused) {
        setEditingParaStart(null);
        onHaptic?.('warning');
        setPendingParaConfirm(
          (prev) => prev ?? buildParaConfirmState(nextSess),
        );
      }
    },
    [
      doc.annotations,
      annotatedParagraphs,
      currentText,
      onApplyAiSuggestion,
      editingParaStart,
      onHaptic,
      buildParaConfirmState,
    ],
  );

  const splitContainerClass = revisionMode
    ? `arc-revision-split ${isLandscapeSplit ? 'is-landscape' : 'is-portrait'} ${keyboardOpen ? 'is-keyboard-open' : ''} ${hideRevisionPane ? 'is-hide-revision' : ''}`
    : '';

  const renderAnnotatedParagraphContent = (p: {
    start: number;
    end: number;
    text: string;
    anns: typeof doc.annotations;
  }) => {
    const sorted = p.anns
      .map((a) => ({
        ann: a,
        relStart: Math.max(0, a.anchorStart - p.start),
        relEnd: Math.min(p.text.length, a.anchorEnd - p.start),
      }))
      .filter((r) => r.relEnd > r.relStart)
      .sort((a, b) => a.relStart - b.relStart);

    const nodes: React.ReactNode[] = [];
    let cursor = 0;
    for (const item of sorted) {
      if (item.relStart > cursor) {
        nodes.push(p.text.slice(cursor, item.relStart));
      }
      const start = Math.max(cursor, item.relStart);
      if (item.relEnd > start) {
        const cls =
          (item.ann.type === 'comment' ? 'cm-arc-comment' : 'cm-arc-revision') +
          (selectedId === item.ann.id ? ' cm-arc-selected' : '');
        nodes.push(
          <span
            key={item.ann.id}
            data-ann-id={item.ann.id}
            className={cls}
          >
            {p.text.slice(start, item.relEnd)}
          </span>,
        );
        cursor = item.relEnd;
      }
    }
    if (cursor < p.text.length) {
      nodes.push(p.text.slice(cursor));
    }
    if (p.text.length === 0 || p.text.endsWith('\n')) {
      nodes.push('\u200B');
    }
    return nodes;
  };

  const reviewStrategy = settings.reviewEditStrategy ?? 'smart-split';

  const startParagraphEditSession = (
    p: { start: number; end: number; text: string; anns: typeof doc.annotations },
    cursorOffset?: number,
    annIdHint?: string,
  ) => {
    if (doc.isSealed) return;
    if (paraSessionRef.current && paraSessionRef.current.paraStart !== p.start && paraSessionRef.current.dirty) {
      setPendingParaConfirm((prev) => prev ?? buildParaConfirmState(paraSessionRef.current!));
      return;
    }
    if (!paraSessionRef.current || paraSessionRef.current.paraStart !== p.start) {
      paraSessionRef.current = {
        paraStart: p.start,
        annId:
          annIdHint ??
          (selectedId && p.anns.some((a) => a.id === selectedId) ? selectedId : p.anns[0].id),
        originalFullText: currentText,
        originalParaText: p.text,
        latestParaText: p.text,
        dirty: false,
      };
    }
    focusParaEditor(p.start, cursorOffset);
  };
  startParaEditRef.current = startParagraphEditSession;

  const renderOriginalEditorPane = () => {
    if (revisionMode) {
      const isZh = settings.locale === 'zh-CN';
      return (
        <div
          key="revision-original-pane"
          data-tour="revision-original-pane"
          className="arc-revision-original-pane"
          onFocusCapture={() => setKeyboardFocusZone('original')}
          style={{
            flex: hideRevisionPane ? '1 1 0%' : `0 0 ${(effectiveSplitRatio * 100).toFixed(2)}%`,
            minHeight: 0,
            minWidth: 0,
            position: 'relative',
            display: 'flex',
            flexDirection: 'column',
            background: 'transparent',
          }}
        >
          <div
            ref={revisionParaScrollRef}
            className="arc-revision-paragraphs-scroll"
            onContextMenu={(e) => {
              if (typeof navigator !== 'undefined' && navigator.maxTouchPoints > 0) return;
              e.preventDefault();
              const target = e.target as HTMLElement | null;
              const annEl = target?.closest('[data-ann-id]') as HTMLElement | null;
              const annId = annEl?.getAttribute('data-ann-id') ?? null;
              const activeEl = document.activeElement;
              let selectedText = '';
              let selFrom: number | undefined;
              let selTo: number | undefined;
              if (activeEl instanceof HTMLTextAreaElement && activeEl.selectionStart !== activeEl.selectionEnd) {
                selectedText = activeEl.value.slice(activeEl.selectionStart, activeEl.selectionEnd);
                const blockEl = activeEl.closest('[data-para-start]');
                const paraStart = Number(blockEl?.getAttribute('data-para-start') ?? '0');
                selFrom = paraStart + activeEl.selectionStart;
                selTo = paraStart + activeEl.selectionEnd;
              } else {
                const mirrorEl = target?.closest('.arc-revision-para-mirror') as HTMLElement | null;
                const blockEl = target?.closest('[data-para-start]');
                const paraStart = Number(blockEl?.getAttribute('data-para-start') ?? '0');
                const mirrorSel = getMirrorSelectionOffsets(mirrorEl, currentText.length - paraStart);
                if (mirrorSel) {
                  selectedText = mirrorSel.text;
                  selFrom = paraStart + mirrorSel.from;
                  selTo = paraStart + mirrorSel.to;
                } else {
                  selectedText = typeof window !== 'undefined' ? window.getSelection()?.toString() ?? '' : '';
                }
              }
              onHaptic?.('medium');
              if (annId) setSelectedId(annId);
              openSelectionCapsule({
                x: e.clientX,
                y: e.clientY,
                annotationId: annId,
                hasSelection: selectedText.length > 0,
                selectedText,
                selectionFrom: selFrom,
                selectionTo: selTo,
              });
            }}
            onPointerDown={(e) => {
              if (e.button !== 0 && e.pointerType === 'mouse') return;
              const target = e.target as HTMLElement | null;
              if (target?.closest('textarea')) {
                clearRevLp();
                return;
              }
              longPressFiredRevRef.current = false;
              const domSel = typeof window !== 'undefined' ? window.getSelection()?.toString() ?? '' : '';
              if (domSel.length > 0) {
                clearRevLp();
                return;
              }
              clearRevLp();
              lpRevStartRef.current = { x: e.clientX, y: e.clientY };
              const annEl = target?.closest('[data-ann-id]') as HTMLElement | null;
              const annId = annEl?.getAttribute('data-ann-id') ?? null;
              lpRevTimerRef.current = window.setTimeout(() => {
                lpRevTimerRef.current = null;
                const curDomSel = typeof window !== 'undefined' ? window.getSelection()?.toString() ?? '' : '';
                if (curDomSel.length > 0) return;
                longPressFiredRevRef.current = true;
                onHaptic?.('medium');
                if (annId) setSelectedId(annId);
                setLongPressMenu({
                  x: lpRevStartRef.current?.x ?? e.clientX,
                  y: lpRevStartRef.current?.y ?? e.clientY,
                  annotationId: annId,
                });
              }, 480);
            }}
            onPointerMove={(e) => {
              if (!lpRevStartRef.current || lpRevTimerRef.current === null) return;
              if (Math.hypot(e.clientX - lpRevStartRef.current.x, e.clientY - lpRevStartRef.current.y) > 8) {
                clearRevLp();
              }
            }}
            onPointerUp={clearRevLp}
            onPointerCancel={clearRevLp}
          >
            {annotatedParagraphs.length === 0 ? (
              <div style={{ padding: 24, textAlign: 'center', color: 'var(--text-muted)', fontSize: 13 }}>
                {isZh
                  ? '当前文档暂无批注或修订对应的段落'
                  : 'No annotated or revised paragraphs in this document'}
              </div>
            ) : (
              annotatedParagraphs.map((p, idx) => {
                const hasSelected = p.anns.some((a) => a.id === selectedId);
                const isEditingThis = editingParaStart === p.start && !doc.isSealed;
                const prevPara = idx > 0 ? annotatedParagraphs[idx - 1] : null;
                const hasSkippedText =
                  prevPara !== null &&
                  currentText.slice(prevPara.end, p.start).trim().length > 0;

                const overlapsInlineAi =
                  aiInlineSession !== null &&
                  p.start <= aiInlineSession.containerTo &&
                  p.end >= aiInlineSession.containerFrom;
                const isFirstOverlappingInlineAi =
                  overlapsInlineAi &&
                  !annotatedParagraphs
                    .slice(0, idx)
                    .some(
                      (prevP) =>
                        aiInlineSession !== null &&
                        prevP.start <= aiInlineSession.containerTo &&
                        prevP.end >= aiInlineSession.containerFrom,
                    );
                if (overlapsInlineAi && !isFirstOverlappingInlineAi) {
                  return null;
                }

                return (
                  <React.Fragment key={p.start}>
                    {hasSkippedText && (
                      <div className="arc-revision-para-gap-omission" aria-hidden="true">
                        <span>{isZh ? '已略过无批注正文' : 'Unannotated text omitted'}</span>
                      </div>
                    )}
                    <div
                      data-para-start={p.start}
                      className={`arc-revision-para-block ${hasSelected ? 'is-focused-para' : ''} ${isEditingThis ? 'is-editing-para' : ''}`}
                    >
                      <div className="arc-revision-para-meta">
                        <span className="arc-revision-para-meta-label">
                          <span>
                            {isZh
                              ? `关联片段 ${idx + 1} · ${p.anns.length} 处标记`
                              : `Segment ${idx + 1} · ${p.anns.length} mark(s)`}
                          </span>
                        </span>
                        {!doc.isSealed && !isFirstOverlappingInlineAi && (
                          <button
                            type="button"
                            className={`arc-revision-para-edit-chip ${isEditingThis ? 'is-active' : ''}`}
                            onMouseDown={(e) => e.preventDefault()}
                            onClick={(e) => {
                              e.stopPropagation();
                              if (isEditingThis) {
                                activeParaTextareaRef.current?.blur();
                                return;
                              }
                              onHaptic?.('light');
                              startParagraphEditSession(p, p.text.length);
                            }}
                          >
                            {isEditingThis ? <Check size={11} /> : <Pencil size={11} />}
                            <span>{isEditingThis ? (isZh ? '完成' : 'Done') : isZh ? '编辑' : 'Edit'}</span>
                          </button>
                        )}
                      </div>

                      {isFirstOverlappingInlineAi ? (
                        renderAiInlineCard()
                      ) : (
                      <div className="arc-revision-para-stack">
                        <div
                          ref={(el) => {
                            if (el) paraMirrorMapRef.current.set(p.start, el);
                            else paraMirrorMapRef.current.delete(p.start);
                          }}
                          className="arc-revision-para-mirror"
                          onMouseUp={() => {
                            if (!aiInlineEnabled || doc.isSealed || aiInlineSession || isEditingThis) return;
                            const mirrorSel = getMirrorSelectionOffsets(
                              paraMirrorMapRef.current.get(p.start) ?? null,
                              p.text.length,
                            );
                            if (mirrorSel) {
                              openSelectionCapsule({
                                x: (mirrorSel.rect.left + mirrorSel.rect.right) * 0.5,
                                y: mirrorSel.rect.top,
                                annotationId: null,
                                hasSelection: true,
                                selectedText: mirrorSel.text,
                                selectionFrom: p.start + mirrorSel.from,
                                selectionTo: p.start + mirrorSel.to,
                              });
                            }
                          }}
                          onClick={(e) => {
                            if (longPressFiredRevRef.current) {
                              longPressFiredRevRef.current = false;
                              return;
                            }
                            if (isEditingThis) return;
                            const domSel = typeof window !== 'undefined' ? window.getSelection()?.toString() ?? '' : '';
                            if (domSel.length > 0) return;

                            const target = e.target as HTMLElement | null;
                            const annEl = target?.closest('[data-ann-id]') as HTMLElement | null;
                            const clickedAnnId = annEl?.getAttribute('data-ann-id') ?? null;

                            const now = Date.now();
                            const prevTap = lastRevTapRef.current;
                            const isDoubleTap =
                              prevTap !== null &&
                              prevTap.paraStart === p.start &&
                              now - prevTap.time <= 340 &&
                              Math.hypot(e.clientX - prevTap.x, e.clientY - prevTap.y) <= 28;
                            lastRevTapRef.current = isDoubleTap
                              ? null
                              : { paraStart: p.start, time: now, x: e.clientX, y: e.clientY };

                            if (doc.isSealed) {
                              if (clickedAnnId) {
                                onHaptic?.('selection');
                                setSelectedId(clickedAnnId);
                              }
                              return;
                            }

                            if (isDoubleTap) {
                              const offset = getCharOffsetAtPoint(
                                paraMirrorMapRef.current.get(p.start) ?? null,
                                e.clientX,
                                e.clientY,
                                p.text.length,
                              );
                              if (clickedAnnId) setSelectedId(clickedAnnId);
                              onHaptic?.('light');
                              startParagraphEditSession(p, offset, clickedAnnId ?? undefined);
                              return;
                            }

                            if (clickedAnnId) {
                              onHaptic?.('selection');
                              setSelectedId(clickedAnnId);
                              return;
                            }

                            if (reviewStrategy === 'smart-split') {
                              const offset = getCharOffsetAtPoint(
                                paraMirrorMapRef.current.get(p.start) ?? null,
                                e.clientX,
                                e.clientY,
                                p.text.length,
                              );
                              onHaptic?.('light');
                              startParagraphEditSession(p, offset);
                            } else {
                              onHaptic?.('selection');
                              if (!hasSelected && p.anns[0]) {
                                setSelectedId(p.anns[0].id);
                              }
                            }
                          }}
                        >
                          {renderAnnotatedParagraphContent(p)}
                        </div>

                        <textarea
                          ref={(el) => {
                            if (el) paraTextareaMapRef.current.set(p.start, el);
                            else paraTextareaMapRef.current.delete(p.start);
                            if (isEditingThis) {
                              (activeParaTextareaRef as React.MutableRefObject<HTMLTextAreaElement | null>).current = el;
                            }
                          }}
                          className={`arc-revision-para-textarea-inline ${isEditingThis ? 'is-active' : 'is-inactive'}`}
                          rows={1}
                          value={p.text}
                          readOnly={doc.isSealed || !isEditingThis}
                          tabIndex={isEditingThis ? 0 : -1}
                          aria-hidden={!isEditingThis}
                          spellCheck={false}
                          onScroll={(e) => {
                            if (e.currentTarget.scrollTop !== 0) {
                              e.currentTarget.scrollTop = 0;
                            }
                          }}
                          onChange={(e) => {
                            const nextPara = e.target.value;
                            const nextFull =
                              currentText.slice(0, p.start) + nextPara + currentText.slice(p.end);
                            if (paraSessionRef.current && paraSessionRef.current.paraStart === p.start) {
                              paraSessionRef.current.dirty = nextPara !== paraSessionRef.current.originalParaText;
                              paraSessionRef.current.latestParaText = nextPara;
                            }
                            onTextChange(nextFull);
                          }}
                          onMouseUp={(e) => {
                            if (!aiInlineEnabled || doc.isSealed || aiInlineSession) return;
                            const ta = e.currentTarget;
                            if (ta.selectionEnd > ta.selectionStart) {
                              const selText = ta.value.slice(ta.selectionStart, ta.selectionEnd);
                              if (selText.trim()) {
                                const rect = ta.getBoundingClientRect();
                                openSelectionCapsule({
                                  x: e.clientX || (rect.left + rect.right) * 0.5,
                                  y: e.clientY || rect.top,
                                  annotationId: null,
                                  hasSelection: true,
                                  selectedText: selText,
                                  selectionFrom: p.start + ta.selectionStart,
                                  selectionTo: p.start + ta.selectionEnd,
                                });
                              }
                            }
                          }}
                          onBlur={() => {
                            setEditingParaStart((prev) => (prev === p.start ? null : prev));
                            if (suppressBlurConfirmRef.current) return;
                            const sess = paraSessionRef.current;
                            if (sess && sess.paraStart === p.start && sess.dirty) {
                              setPendingParaConfirm((prev) => prev ?? buildParaConfirmState(sess));
                            } else if (sess && sess.paraStart === p.start) {
                              paraSessionRef.current = null;
                            }
                          }}
                        />
                      </div>
                      )}
                    </div>
                  </React.Fragment>
                );
              })
            )}
          </div>

          {!doc.officePreview && (
            <MobileQuickFormatBar
              isZh={settings.locale === 'zh-CN'}
              inRevisionMode
              keyboardDocked={keyboardOpen && !isLandscapeSplit}
              showFormatCategories={!useMobileSheets || keyboardOpen}
              readOnly={doc.isSealed}
              activeFormat={activeFormat}
              splitPreview={splitPreview}
              canUndo={canUndo}
              canRedo={canRedo}
              openAnnotationCount={openAnnotationCount}
              phrasebankActive={mobilePbSheetOpen}
              freeCursorDisabled={doc.isSealed}
              onFreeCursorStart={handleFreeCursorStart}
              onFreeCursorMove={handleFreeCursorMove}
              onFreeCursorEnd={handleFreeCursorEnd}
              onUndo={() => onUndo?.()}
              onRedo={() => onRedo?.()}
              onInsertSnippet={handleQuickInsert}
              onApplyFormat={handleQuickFormat}
              onToggleFormat={() =>
                onFormatChange?.(activeFormat === 'markdown' ? 'latex' : 'markdown')
              }
              onToggleSplitPreview={() => onToggleSplitPreview?.()}
              onOpenAnnotations={() => {
                if (!triggerDirtyParaConfirm(true)) {
                  onSetRevisionMode?.(false);
                }
              }}
              onTogglePhrasebank={() => {
                if (!pbSettings.enabled) {
                  onUpdatePhrasebankSettings({ enabled: true, collapsed: false });
                }
                onSetCapsuleDismissed(false);
                setMobilePbSheetOpen((v) => !v);
              }}
              onOpenCameraScan={() => onOpenCameraScan?.()}
              onSaveMilestone={() => onSaveMilestone?.()}
              onHaptic={(p) => onHaptic?.(p)}
            />
          )}
        </div>
      );
    }

    return (
      <div
        ref={editorScrollRef}
        className="arc-editor-pane"
        onScroll={handleEditorScroll}
      >
        <div key={`${doc.id}-${activeFormat}`} className="arc-doc-transition">
          <div className="arc-editor-banner">
            <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
              <Sparkles size={14} color="var(--accent)" />
              <span>
                {doc.coverXmlNodes.length > 0
                  ? `${dict.editor.coverStrippedPrefix} ${doc.coverXmlNodes.length} ${dict.editor.coverStrippedSuffix}`
                  : `${dict.editor.editHintPrefix} ${undoKeyLabel} / ${redoKeyLabel}`}
              </span>
            </div>
            <div data-tour="editor-ai-bar" style={{ display: 'flex', alignItems: 'center', gap: 6, flexWrap: 'wrap' }}>
              <button
                data-tour="editor-ai-policy-btn"
                className="arc-btn"
                style={{ height: 24, fontSize: 11, padding: '0 8px' }}
                onClick={onCycleAiPolicy}
                title={dict.editor.aiPolicyTip}
              >
                {dict.editor.aiPolicyLabel}
                {effectiveAiPolicy === 'cloud-or-local'
                  ? dict.editor.aiCloudLocal
                  : effectiveAiPolicy === 'local-only'
                    ? dict.editor.aiLocalOnly
                    : dict.editor.aiDisabled}
              </button>
              {onOpenSkillsManager && (
                <button
                  className={`arc-btn ${enabledSkills.length > 0 ? 'arc-btn-primary' : ''}`}
                  style={{ height: 24, fontSize: 11, padding: '0 8px' }}
                  onClick={onOpenSkillsManager}
                  title={
                    enabledSkills.length > 0
                      ? `${dict.editor.skillsEnabledTip}\n${enabledSkills.map((s) => `• ${s.name}`).join('\n')}`
                      : dict.editor.skillsDisabledTip
                  }
                >
                  Skills: {enabledSkills.length > 0 ? `${enabledSkills.length} ${dict.editor.skillsEnabledCount}` : dict.editor.skillsOff}
                </button>
              )}
              {!doc.officePreview && capsuleScopeMatches && (
                <button
                  className={`arc-btn ${capsuleActive ? 'arc-btn-primary' : ''}`}
                  style={{ height: 24, fontSize: 11, padding: '0 8px' }}
                  onClick={() => {
                    if (!pbSettings.enabled) {
                      onUpdatePhrasebankSettings({ enabled: true, collapsed: false });
                      onSetCapsuleDismissed(false);
                    } else if (capsuleDismissed) {
                      onSetCapsuleDismissed(false);
                    } else {
                      onSetCapsuleDismissed(true);
                    }
                  }}
                  data-arc-tooltip={
                    !pbSettings.enabled
                      ? dict.editor.phrasebankReenableTip
                      : capsuleDismissed
                        ? deviceEnv?.isTouch
                          ? settings.locale === 'zh-CN'
                            ? '打开学术写作句库'
                            : 'Open Academic Phrasebank'
                          : dict.editor.phrasebankShowTip
                        : deviceEnv?.isTouch
                          ? settings.locale === 'zh-CN'
                            ? '暂时隐藏学术写作句库'
                            : 'Temporarily hide Phrasebank'
                          : dict.editor.phrasebankHideTip
                  }
                >
                  <GraduationCap size={12} />
                  <span>
                    {!pbSettings.enabled
                      ? dict.editor.phrasebankEnableBtn
                      : capsuleDismissed
                        ? deviceEnv?.isTouch
                          ? settings.locale === 'zh-CN'
                            ? '学术句库'
                            : 'Phrasebank'
                          : dict.editor.phrasebankBtn
                        : dict.editor.phrasebankActiveBtn}
                  </span>
                </button>
              )}
              {doc.citationsSidecar.length > 0 && (
                <span className="arc-badge" title={dict.editor.citationsTip}>
                  {dict.editor.citationsProtectedPrefix} {doc.citationsSidecar.length} {dict.editor.citationsProtectedSuffix}
                </span>
              )}
              {!doc.officePreview && onInsertPageBreak && !doc.isSealed && (
                <button
                  type="button"
                  className="arc-btn"
                  style={{ height: 24, fontSize: 11, padding: '0 7px' }}
                  onClick={onInsertPageBreak}
                  title={settings.locale === 'zh-CN' ? '插入分页符' : 'Insert Page Break'}
                >
                  <Plus size={11} />
                  <span>{settings.locale === 'zh-CN' ? '分页' : 'Page'}</span>
                </button>
              )}
              {!doc.officePreview && onInsertSectionBreak && !doc.isSealed && (
                <button
                  type="button"
                  className="arc-btn"
                  style={{ height: 24, fontSize: 11, padding: '0 7px' }}
                  onClick={onInsertSectionBreak}
                  title={settings.locale === 'zh-CN' ? '插入分节符' : 'Insert Section Break'}
                >
                  <Plus size={11} />
                  <span>{settings.locale === 'zh-CN' ? '分节' : 'Sec'}</span>
                </button>
              )}
              {!doc.officePreview && onInsertToc && !doc.isSealed && (
                <button
                  type="button"
                  className="arc-btn"
                  style={{ height: 24, fontSize: 11, padding: '0 7px' }}
                  onClick={onInsertToc}
                  title={settings.locale === 'zh-CN' ? '插入自动目录' : 'Insert TOC'}
                >
                  <Plus size={11} />
                  <span>{settings.locale === 'zh-CN' ? '目录' : 'TOC'}</span>
                </button>
              )}
              {!doc.officePreview && onOpenDocumentLayout && (
                <button
                  type="button"
                  className="arc-btn"
                  style={{ height: 24, fontSize: 11, padding: '0 8px' }}
                  onClick={() => onOpenDocumentLayout({ tab: 'sections' })}
                  title={settings.locale === 'zh-CN' ? '配置分节、页眉页脚、页码与目录' : 'Document Layout, Headers & TOC'}
                >
                  <Layers size={11} />
                  <span>{settings.locale === 'zh-CN' ? '版式' : 'Layout'}</span>
                </button>
              )}
            </div>
          </div>

          {doc.isSealed && (
            <div
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: 8,
                padding: '8px 12px',
                marginBottom: 12,
                borderRadius: 'var(--arc-radius-sm)',
                background: 'rgba(220, 38, 38, 0.1)',
                color: '#dc2626',
                fontSize: 12.5,
                fontWeight: 600,
              }}
            >
              <ShieldAlert size={15} />
              <span>
                {dict.editor.sealedBannerPrefix}（SHA-256: {doc.sealedHash?.slice(0, 12)}...）{dict.editor.sealedBannerSuffix}
              </span>
            </div>
          )}

          <DocumentEditor
            ref={documentEditorRef}
            value={currentText}
            format={activeFormat}
            readOnly={doc.isSealed}
            isZh={settings.locale === 'zh-CN'}
            typographyKey={typoKey}
            annotations={doc.annotations}
            layoutSidecar={doc.layoutSidecar}
            hoveredAnnotationId={hoveredId}
            selectedAnnotationId={selectedId}
            aiInlineRevisionEnabled={aiInlineEnabled}
            aiInlineBlockRange={
              aiInlineSession
                ? {
                    from: aiInlineSession.containerFrom,
                    to: aiInlineSession.containerTo,
                    id: aiInlineSession.id,
                  }
                : null
            }
            renderAiInlineCard={renderAiInlineCard}
            onChange={onTextChange}
            onSelectionChange={setSelectionInfo}
            onHoverAnnotation={setHoveredId}
            onEditStructureAnchor={(target) => {
              if (target.kind === 'section-break') {
                onOpenDocumentLayout?.({ tab: 'sections', sectionId: target.id });
              } else {
                onOpenDocumentLayout?.({ tab: 'toc', tocId: target.id });
              }
            }}
            onDeleteStructureAnchor={(from, to) => onDeleteStructureAnchor?.(from, to)}
            onClickAnnotation={(id) => {
              if (!filteredAnnotations.some((a) => a.id === id)) {
                setAnnFilter(DEFAULT_ANNOTATION_FILTER);
              }
              setSelectedId(id);
              onHaptic?.('selection');
              alignViewportToAnnotation(id, 'editor');
            }}
            onLongPressMenu={(info) => {
              onHaptic?.('medium');
              if (info.annotationId) {
                setSelectedId(info.annotationId);
              }
              openSelectionCapsule(info);
            }}
            onSelectionCapsuleTrigger={(info) => {
              openSelectionCapsule(info);
            }}
            onAnchorsMeasured={setAnchors}
            scrollContainerRef={editorScrollRef}
          />
        </div>
      </div>
    );
  };

  return (
    <main ref={workspaceRef} data-tour="workspace-main" className={`arc-workspace ${isPhone ? 'is-phone' : ''}`}>
      {revisionMode ? (
        <div ref={revisionSplitRef} className={splitContainerClass}>
          {renderOriginalEditorPane()}
          {!hideRevisionPane && (
            <ResizeSash
              orientation={isLandscapeSplit ? 'vertical' : 'horizontal'}
              title={
                settings.locale === 'zh-CN'
                  ? '拖动调整分屏比例 · 右键切换左右/上下分屏'
                  : 'Drag to resize · Right-click to switch split layout'
              }
              onPointerDown={(e) => {
                if (e.pointerType === 'mouse' && e.button !== 0) return;
                const box = revisionSplitRef.current?.getBoundingClientRect();
                const total = isLandscapeSplit ? (box?.width ?? window.innerWidth) : (box?.height ?? window.innerHeight);
                const initialPx = splitRatio * total;
                startResizeDrag({
                  event: e,
                  axis: isLandscapeSplit ? 'x' : 'y',
                  initialSize: initialPx,
                  min: total * 0.24,
                  max: total * 0.76,
                  onResize: (nextPx) => {
                    setSplitRatio(Math.max(0.24, Math.min(0.76, nextPx / Math.max(1, total))));
                  },
                });
              }}
              onContextMenu={(e) => {
                e.preventDefault();
                e.stopPropagation();
                onHaptic?.('medium');
                setSplitLayoutMenu({ x: e.clientX, y: e.clientY });
              }}
            />
          )}
          <div
            key="revision-pane-wrap"
            style={{
              flex: '1 1 0%',
              minHeight: 0,
              minWidth: 0,
              display: hideRevisionPane ? 'none' : 'flex',
              flexDirection: 'column',
            }}
            onFocusCapture={(e) => {
              setKeyboardFocusZone('revision');
              const target = e.target as HTMLElement | null;
              if (target && (target.tagName === 'TEXTAREA' || target.tagName === 'INPUT')) {
                window.setTimeout(() => {
                  target.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
                }, 120);
              }
            }}
            onBlurCapture={(e) => {
              if (!e.currentTarget.contains(e.relatedTarget as Node | null)) {
                setKeyboardFocusZone((prev) => (prev === 'revision' ? null : prev));
              }
            }}
          >
            <RevisionSplitWorkspace
              docId={doc.id}
              annotations={doc.annotations}
              selectedId={selectedId}
              documentText={currentText}
              settings={settings}
              effectiveAiPolicy={effectiveAiPolicy}
              readOnly={doc.isSealed}
              allStickers={allStickers}
              archiveStickers={archiveStickers}
              onAddCustomSticker={(stk) => setCustomStickers((prev) => [...prev, stk])}
              onDeleteCustomSticker={(id) =>
                setCustomStickers((prev) => prev.filter((s) => s.id !== id))
              }
              onAddArchiveSticker={(item) => setArchiveStickers((prev) => [...prev, item])}
              onUpdateArchiveSticker={(archiveId, patch) =>
                setArchiveStickers((prev) =>
                  prev.map((a) => (a.id === archiveId ? { ...a, ...patch } : a)),
                )
              }
              onSelect={handleRevisionSelectNote}
              onLocate={(id) => {
                scrollRevisionParaToAnn(id);
              }}
              onJumpToPosition={(pos) => {
                scrollRevisionParaToPos(pos);
              }}
              onAcceptRevision={onAcceptRevision}
              onRejectRevision={onRejectRevision}
              onToggleResolveComment={onToggleResolveComment}
              onReplyComment={onReplyComment}
              onApplyAiSuggestion={handleRevisionApplyAiSuggestion}
              onHaptic={(p) => onHaptic?.(p)}
            />
          </div>
        </div>
      ) : (
        !showPhonePreviewOnly && renderOriginalEditorPane()
      )}

      {showPhonePreviewOnly && (
        <div ref={previewScrollRef} className="arc-preview-pane is-phone-full" onScroll={handlePreviewScroll}>
          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: 12 }}>
            <span style={{ fontSize: 12, color: 'var(--text-muted)' }}>{dict.editor.previewSubtitle}</span>
            {onToggleSplitPreview && (
              <button
                type="button"
                className="arc-btn arc-btn-primary"
                style={{ height: 30, fontSize: 12 }}
                onClick={() => {
                  onHaptic?.('selection');
                  onToggleSplitPreview();
                }}
              >
                {dict.editor.backToEdit}
              </button>
            )}
          </div>
          {doc.officePreview ? (
            <OfficePreviewPane isZh={settings.locale === 'zh-CN'} title={doc.title} preview={doc.officePreview} />
          ) : (
            previewBlocks.map((blk, i) =>
              renderPreviewBlock(blk, i, {
                doc,
                activeFormat,
                isZh: settings.locale === 'zh-CN',
                onOpenDocumentLayout,
              }),
            )
          )}
        </div>
      )}

      <div
        className={`arc-collapsible-pane ${showPreview ? '' : 'is-collapsed'}`}
        style={{ width: showPreview ? previewWidth + 6 : 0 }}
      >
        <ResizeSash
          orientation="vertical"
          title={dict.editor.resizePreviewTip}
          onPointerDown={(e) =>
            startResizeDrag({
              event: e,
              axis: 'x',
              initialSize: previewWidth,
              min: 220,
              max: 680,
              invert: true,
              onResize: onResizePreview,
            })
          }
        />
        <div ref={previewScrollRef} className="arc-preview-pane" onScroll={handlePreviewScroll}>
          {doc.officePreview ? (
            <OfficePreviewPane isZh={settings.locale === 'zh-CN'} title={doc.title} preview={doc.officePreview} />
          ) : (
            <>
              <div style={{ fontSize: 11.5, color: 'var(--text-muted)', marginBottom: 12 }}>
                {dict.editor.previewSubtitle}
              </div>
              {previewBlocks.map((blk, i) =>
                renderPreviewBlock(blk, i, {
                  doc,
                  activeFormat,
                  isZh: settings.locale === 'zh-CN',
                  onOpenDocumentLayout,
                }),
              )}
            </>
          )}
        </div>
      </div>

      <div
        className={`arc-collapsible-pane ${showAnnotations ? '' : 'is-collapsed'}`}
        style={{ width: showAnnotations ? annotationWidth + 6 : 0 }}
      >
        <ResizeSash
          orientation="vertical"
          title={dict.editor.resizeAnnotationTip}
          onPointerDown={(e) =>
            startResizeDrag({
              event: e,
              axis: 'x',
              initialSize: annotationWidth,
              min: 230,
              max: 580,
              invert: true,
              onResize: onResizeAnnotation,
            })
          }
        />
        <div className="arc-annotation-column">
          {(doc.annotations.length > 0 || filterActive) && (
            <div className="arc-annotation-toolbar">
              <div className="arc-annotation-search">
                <Search size={13} style={{ color: 'var(--text-muted)', flexShrink: 0 }} />
                <input
                  type="text"
                  value={annFilter.query}
                  onChange={(e) =>
                    setAnnFilter((prev) => ({ ...prev, query: e.target.value }))
                  }
                  placeholder={dict.annotations.searchPlaceholder}
                  aria-label={dict.annotations.searchPlaceholder}
                />
                {annFilter.query && (
                  <button
                    type="button"
                    className="arc-ann-clear-btn"
                    onClick={() => setAnnFilter((prev) => ({ ...prev, query: '' }))}
                    aria-label={dict.annotations.clearFilters}
                  >
                    <X size={12} />
                  </button>
                )}
                <span className="arc-badge" style={{ fontSize: 10.5, flexShrink: 0 }}>
                  {filteredAnnotations.length}/{annStats.total}
                </span>
              </div>

              <div className="arc-annotation-filter-row">
                {(['all', 'open', 'handled'] as const).map((statusKey) => {
                  const label =
                    statusKey === 'all'
                      ? `${dict.annotations.filterAll} (${annStats.total})`
                      : statusKey === 'open'
                        ? `${dict.annotations.filterOpen} (${annStats.open})`
                        : `${dict.annotations.filterHandled} (${annStats.handled})`;
                  return (
                    <button
                      key={statusKey}
                      type="button"
                      className={`arc-ann-chip ${annFilter.status === statusKey ? 'is-active' : ''}`}
                      onClick={() =>
                        setAnnFilter((prev) => ({ ...prev, status: statusKey }))
                      }
                    >
                      {label}
                    </button>
                  );
                })}
                <span className="arc-ann-chip-sep" aria-hidden="true" />
                {(['all', 'comment', 'revision'] as const).map((typeKey) => {
                  const label =
                    typeKey === 'all'
                      ? dict.annotations.filterAll
                      : typeKey === 'comment'
                        ? `${dict.annotations.filterComment} (${annStats.comments})`
                        : `${dict.annotations.filterRevision} (${annStats.revisions})`;
                  return (
                    <button
                      key={typeKey}
                      type="button"
                      className={`arc-ann-chip ${annFilter.type === typeKey ? 'is-active' : ''}`}
                      onClick={() =>
                        setAnnFilter((prev) => ({ ...prev, type: typeKey }))
                      }
                    >
                      {label}
                    </button>
                  );
                })}
              </div>

              {!doc.isSealed &&
                (filteredStats.openRevisions > 0 || filteredStats.openComments > 0) && (
                  <div className="arc-annotation-batch-row">
                    {filteredStats.openRevisions > 0 && (
                      <>
                        {onBatchAcceptRevisions && (
                          <button
                            type="button"
                            className="arc-btn arc-btn-primary"
                            style={{ height: 24, fontSize: 11, padding: '0 8px' }}
                            onClick={() => {
                              const ids = filteredAnnotations
                                .filter((a) => a.type === 'revision' && a.status === 'open')
                                .map((a) => a.id);
                              onBatchAcceptRevisions(ids);
                            }}
                          >
                            <Check size={11} />
                            <span>
                              {dict.annotations.batchAcceptRevisions} ({filteredStats.openRevisions})
                            </span>
                          </button>
                        )}
                        {onBatchRejectRevisions && (
                          <button
                            type="button"
                            className="arc-btn"
                            style={{ height: 24, fontSize: 11, padding: '0 8px' }}
                            onClick={() => {
                              const ids = filteredAnnotations
                                .filter((a) => a.type === 'revision' && a.status === 'open')
                                .map((a) => a.id);
                              onBatchRejectRevisions(ids);
                            }}
                          >
                            <X size={11} />
                            <span>
                              {dict.annotations.batchRejectRevisions} ({filteredStats.openRevisions})
                            </span>
                          </button>
                        )}
                      </>
                    )}
                    {filteredStats.openComments > 0 && onBatchResolveComments && (
                      <button
                        type="button"
                        className="arc-btn"
                        style={{ height: 24, fontSize: 11, padding: '0 8px' }}
                        onClick={() => {
                          const ids = filteredAnnotations
                            .filter((a) => a.type === 'comment' && a.status === 'open')
                            .map((a) => a.id);
                          onBatchResolveComments(ids);
                        }}
                      >
                        <Check size={11} />
                        <span>
                          {dict.annotations.batchResolveComments} ({filteredStats.openComments})
                        </span>
                      </button>
                    )}
                  </div>
                )}
            </div>
          )}
          <div
            ref={annotationScrollRef}
            data-tour="annotation-sidebar"
            className="arc-annotation-pane"
            onScroll={handleAnnotationScroll}
            onClick={(e) => {
              if (e.target === e.currentTarget && selectedId) {
                setSelectedId(null);
              }
            }}
          >
            <AnnotationSidebar
              dict={dict}
              annotations={filteredAnnotations}
              totalAnnotationCount={doc.annotations.length}
              isFiltered={filterActive}
              onClearFilters={() => setAnnFilter(DEFAULT_ANNOTATION_FILTER)}
              anchors={anchors}
              documentText={currentText}
              settings={settings}
              effectiveAiPolicy={effectiveAiPolicy}
              hoveredId={hoveredId}
              selectedId={selectedId}
              minCanvasHeight={editorScrollHeight}
              scrollContainerRef={annotationScrollRef}
              readOnly={doc.isSealed}
              onHover={setHoveredId}
              onSelect={(id) => {
                setSelectedId(id);
                if (id) {
                  alignViewportToAnnotation(id, 'card');
                }
              }}
              onLocate={(id) => alignViewportToAnnotation(id, 'card')}
              onAcceptRevision={onAcceptRevision}
              onRejectRevision={onRejectRevision}
              onToggleResolveComment={onToggleResolveComment}
              onReplyComment={onReplyComment}
              onApplyAiSuggestion={onApplyAiSuggestion}
              onCardRectsMeasured={handleCardRectsMeasured}
            />
          </div>
        </div>
      </div>

      {showAnnotations && <ArcLinkOverlay activeAnnotation={activeAnn} coords={linkCoords} />}

      <PhrasebankCapsule
        active={capsuleActive}
        docText={currentText}
        readOnly={doc.isSealed}
        settings={settings}
        effectiveAiPolicy={effectiveAiPolicy}
        selectionInfo={selectionInfo}
        editorRef={documentEditorRef}
        isFullscreen={isFullscreen}
        mobileMode={useMobileSheets ? 'fab-sheet' : 'desktop'}
        isTouch={Boolean(deviceEnv?.isTouch)}
        mobileSheetOpen={mobilePbSheetOpen}
        onSetMobileSheetOpen={setMobilePbSheetOpen}
        onHaptic={onHaptic}
        onUpdatePhrasebankSettings={onUpdatePhrasebankSettings}
        onCloseCapsule={() => {
          onSetCapsuleDismissed(true);
          onNotify(dict.editor.capsuleClosedToast);
        }}
        onNotify={onNotify}
      />

      {pendingParaConfirm && (
        <div className="arc-bb-modal-backdrop">
          <div
            className={`arc-bb-modal arc-para-confirm-modal${pendingParaConfirm.step === 'pick-sticker' ? ' is-wide' : ''}`}
            onClick={(e) => e.stopPropagation()}
          >
            {pendingParaConfirm.step === 'confirm' ? (
              pendingParaConfirm.revertConfirm ? (
                <>
                  <strong style={{ fontSize: 14, color: 'var(--text-primary)' }}>
                    {settings.locale === 'zh-CN' ? '二次确认：回退段落修改？' : 'Confirm Revert?'}
                  </strong>
                  <div style={{ fontSize: 12.5, color: 'var(--text-secondary)', lineHeight: 1.5 }}>
                    {settings.locale === 'zh-CN'
                      ? '确定要放弃并撤销刚才对该段落的修改，并重新聚焦该段落吗？'
                      : 'Discard and revert your recent edits to this paragraph and refocus it?'}
                  </div>
                  <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
                    <button
                      type="button"
                      className="arc-btn"
                      style={{ height: 30, fontSize: 12 }}
                      onClick={() =>
                        setPendingParaConfirm((prev) => (prev ? { ...prev, revertConfirm: false } : null))
                      }
                    >
                      {settings.locale === 'zh-CN' ? '返回' : 'Back'}
                    </button>
                    <button
                      type="button"
                      className="arc-btn arc-btn-primary"
                      style={{ height: 30, fontSize: 12, background: '#dc2626', borderColor: '#dc2626' }}
                      onClick={() => {
                        onHaptic?.('warning');
                        onTextChange(pendingParaConfirm.originalFullText);
                        const pStart = pendingParaConfirm.paraStart;
                        const shouldExitRev = Boolean(pendingParaConfirm.exitRevisionAfter);
                        paraSessionRef.current = null;
                        setPendingParaConfirm(null);
                        if (shouldExitRev) {
                          onSetRevisionMode?.(false);
                        } else {
                          focusParaEditor(pStart);
                        }
                      }}
                    >
                      {settings.locale === 'zh-CN' ? '确认回退' : 'Confirm Revert'}
                    </button>
                  </div>
                </>
              ) : (
                <>
                  <strong style={{ fontSize: 14, color: 'var(--text-primary)' }}>
                    {settings.locale === 'zh-CN' ? '确认保存刚才的修改？' : 'Save Paragraph Changes?'}
                  </strong>
                  <div className="arc-para-confirm-preview">
                    {pendingParaConfirm.latestParaText}
                  </div>
                  <div style={{ display: 'flex', flexWrap: 'wrap', justifyContent: 'flex-end', gap: 8 }}>
                    <button
                      type="button"
                      className="arc-btn"
                      style={{ height: 30, fontSize: 12 }}
                      onClick={() => {
                        onHaptic?.('selection');
                        const pStart = pendingParaConfirm.paraStart;
                        setPendingParaConfirm(null);
                        focusParaEditor(pStart);
                      }}
                    >
                      {settings.locale === 'zh-CN' ? '取消' : 'Cancel'}
                    </button>
                    <button
                      type="button"
                      className="arc-btn"
                      style={{ height: 30, fontSize: 12, color: '#dc2626' }}
                      onClick={() => {
                        onHaptic?.('warning');
                        setPendingParaConfirm((prev) => (prev ? { ...prev, revertConfirm: true } : null));
                      }}
                    >
                      {settings.locale === 'zh-CN' ? '取消并回退修改' : 'Cancel & Revert'}
                    </button>
                    <button
                      type="button"
                      className="arc-btn arc-btn-primary"
                      style={{ height: 30, fontSize: 12 }}
                      onClick={() => {
                        onHaptic?.('light');
                        setPendingParaConfirm((prev) => (prev ? { ...prev, step: 'pick-sticker' } : null));
                      }}
                    >
                      {settings.locale === 'zh-CN' ? '选择贴纸保存' : 'Save with Sticker'}
                    </button>
                  </div>
                </>
              )
            ) : (
              (() => {
                const isZhLocale = settings.locale === 'zh-CN';
                const pickedSticker =
                  allStickers.find((s) => s.id === pendingParaConfirm.pickedStickerId) ??
                  allStickers[0] ??
                  DEFAULT_REVISION_STICKERS[0];
                return (
                  <>
                    <strong style={{ fontSize: 14, color: 'var(--text-primary)' }}>
                      {isZhLocale ? '从贴纸库选择贴纸' : 'Choose a Sticker'}
                    </strong>

                    <div className="arc-sticker-preview-stage is-theme">
                      <StickerVisual
                        sticker={pickedSticker}
                        textStyle={pendingParaConfirm.textOverlay}
                        fallbackText={pendingParaConfirm.latestParaText}
                        mode="preview"
                        isZh={isZhLocale}
                      />
                    </div>

                    <StickerPickerTabs
                      allStickers={allStickers}
                      selectedStickerId={pendingParaConfirm.pickedStickerId}
                      activeTab={pendingParaConfirm.pickerTab}
                      onTabChange={(tab) =>
                        setPendingParaConfirm((prev) =>
                          prev ? { ...prev, pickerTab: tab } : null,
                        )
                      }
                      onSelect={(stk) => {
                        onHaptic?.('selection');
                        setPendingParaConfirm((prev) => {
                          if (!prev) return null;
                          const nextOverlay: StickerTextStyle = stk.defaultTextStyle
                            ? {
                                ...stk.defaultTextStyle,
                                text: prev.textOverlay.text || stk.defaultTextStyle.text,
                              }
                            : prev.userTouchedColor
                              ? prev.textOverlay
                              : {
                                  ...prev.textOverlay,
                                  color: stk.defaultTextColor ?? prev.textOverlay.color,
                                  strokeColor:
                                    stk.defaultStrokeColor ?? prev.textOverlay.strokeColor,
                                };
                          return {
                            ...prev,
                            pickedStickerId: stk.id,
                            textOverlay: nextOverlay,
                          };
                        });
                      }}
                      isZh={isZhLocale}
                      surface="theme"
                    />

                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                      <span style={{ fontSize: 12, fontWeight: 600, color: 'var(--text-secondary)' }}>
                        {isZhLocale ? '贴纸叠加文字与样式' : 'Overlay Text & Style'}
                      </span>
                      <button
                        type="button"
                        className="arc-sticker-chip is-theme"
                        onClick={() =>
                          setPendingParaConfirm((prev) =>
                            prev
                              ? { ...prev, showTextCustomizer: !prev.showTextCustomizer }
                              : null,
                          )
                        }
                      >
                        {pendingParaConfirm.showTextCustomizer
                          ? isZhLocale
                            ? '收起样式'
                            : 'Hide'
                          : isZhLocale
                            ? '展开样式'
                            : 'Customize'}
                      </button>
                    </div>

                    {pendingParaConfirm.showTextCustomizer && (
                      <StickerTextStyleControls
                        value={pendingParaConfirm.textOverlay}
                        onChange={(nextStyle) =>
                          setPendingParaConfirm((prev) =>
                            prev ? { ...prev, textOverlay: nextStyle } : null,
                          )
                        }
                        onColorTouched={() =>
                          setPendingParaConfirm((prev) =>
                            prev ? { ...prev, userTouchedColor: true } : null,
                          )
                        }
                        draftFallbackText={pendingParaConfirm.latestParaText}
                        isZh={isZhLocale}
                        surface="theme"
                        compact
                      />
                    )}

                    <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
                      <button
                        type="button"
                        className="arc-btn"
                        style={{ height: 30, fontSize: 12 }}
                        onClick={() =>
                          setPendingParaConfirm((prev) =>
                            prev ? { ...prev, step: 'confirm' } : null,
                          )
                        }
                      >
                        {isZhLocale ? '返回' : 'Back'}
                      </button>
                      <button
                        type="button"
                        className="arc-btn arc-btn-primary"
                        style={{ height: 30, fontSize: 12 }}
                        onClick={() => {
                          const ann = doc.annotations.find(
                            (a) => a.id === pendingParaConfirm.annId,
                          );
                          setArchiveStickers((prev) => [
                            ...prev,
                            {
                              id: `arcstk-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
                              annId: pendingParaConfirm.annId,
                              stickerId: pendingParaConfirm.pickedStickerId,
                              draftText: pendingParaConfirm.latestParaText,
                              snippet: ann?.originalText.slice(0, 24) || ann?.author || '段落修改',
                              savedAt: Date.now(),
                              textOverlay: pendingParaConfirm.textOverlay,
                            },
                          ]);
                          const nextAnn = pendingParaConfirm.nextAnnId;
                          const shouldExitRev = Boolean(pendingParaConfirm.exitRevisionAfter);
                          paraSessionRef.current = null;
                          setPendingParaConfirm(null);
                          if (shouldExitRev) {
                            onSetRevisionMode?.(false);
                          } else if (nextAnn) {
                            setSelectedId(nextAnn);
                          }
                        }}
                      >
                        {isZhLocale ? '就要这个' : 'Use This'}
                      </button>
                    </div>
                  </>
                );
              })()
            )}
          </div>
        </div>
      )}

      {longPressMenu && typeof document !== 'undefined' && createPortal((() => {
        const vw = typeof window !== 'undefined' ? window.innerWidth : 800;
        const vh = typeof window !== 'undefined' ? window.innerHeight : 800;
        const fallbackLeft = Math.max(
          12,
          Math.min(vw - (longPressMenu.hasSelection ? 480 : 280) - 12, longPressMenu.x - 140),
        );
        const fallbackTop = Math.max(56, Math.min(vh - 70, longPressMenu.y - 54));
        const capsuleLeft = capsuleLayout?.left ?? fallbackLeft;
        const capsuleTop = capsuleLayout?.top ?? fallbackTop;
        const formatPlacement: 'top' | 'bottom' =
          capsuleLayout?.placement ?? (capsuleTop > 320 ? 'top' : 'bottom');
        return (
        <div
          className={`arc-longpress-backdrop ${capsulePinned ? 'is-pinned' : ''}`}
          onClick={() => {
            if (!capsulePinned) setLongPressMenu(null);
          }}
          onContextMenu={(e) => {
            e.preventDefault();
            if (!capsulePinned) setLongPressMenu(null);
          }}
        >
          <div
            ref={longPressCapsuleRef}
            className={`arc-longpress-capsule ${capsulePinned ? 'is-pinned' : ''} ${capsulePromptExpanded ? 'has-ai-prompt' : ''}`}
            style={{
              left: capsuleLeft,
              top: capsuleTop,
            }}
            onMouseDown={(e) => {
              if (e.target instanceof HTMLInputElement || e.target instanceof HTMLTextAreaElement) {
                return;
              }
              e.preventDefault();
            }}
            onMouseEnter={() => setCapsuleHovered(true)}
            onMouseLeave={() => setCapsuleHovered(false)}
            onClick={(e) => e.stopPropagation()}
          >
            {capsuleFormatOpen && !doc.isSealed && (
              <DesktopCapsuleFormatPopover
                popoverRef={capsulePopoverRef}
                leftOffset={capsuleLayout?.popoverLeft}
                maxHeight={capsuleLayout?.popoverMaxHeight}
                isZh={settings.locale === 'zh-CN'}
                activeFormat={activeFormat}
                placement={formatPlacement}
                onMouseEnter={() => setCapsuleHovered(true)}
                onMouseLeave={() => setCapsuleHovered(false)}
                onApplyFormat={(commandId, options) => {
                  onHaptic?.('selection');
                  handleQuickFormat(commandId, options);
                  if (!capsulePinned) {
                    setLongPressMenu(null);
                  }
                }}
                onClose={() => setCapsuleFormatOpen(false)}
              />
            )}
            {longPressMenu.hasSelection && (
              <>
                <button
                  type="button"
                  className="arc-btn"
                  style={{ height: 30, fontSize: 12, borderRadius: 999 }}
                  onClick={async () => {
                    onHaptic?.('selection');
                    const text = longPressMenu.selectedText ?? '';
                    try {
                      if (text && typeof navigator !== 'undefined' && navigator.clipboard?.writeText) {
                        await navigator.clipboard.writeText(text);
                      } else {
                        document.execCommand('copy');
                      }
                      onNotify(settings.locale === 'zh-CN' ? '已复制选中文本' : 'Copied');
                    } catch {
                      try {
                        document.execCommand('copy');
                      } catch {
                        // ignore
                      }
                    }
                    setLongPressMenu(null);
                  }}
                >
                  <Copy size={12} />
                  <span>{settings.locale === 'zh-CN' ? '复制' : 'Copy'}</span>
                </button>
                <button
                  type="button"
                  className="arc-btn"
                  disabled={doc.isSealed}
                  style={{ height: 30, fontSize: 12, borderRadius: 999 }}
                  onClick={async () => {
                    onHaptic?.('selection');
                    if (doc.isSealed) return;
                    let clipText = '';
                    try {
                      if (typeof navigator !== 'undefined' && navigator.clipboard?.readText) {
                        clipText = await navigator.clipboard.readText();
                      }
                    } catch {
                      // fallback below
                    }
                    if (
                      clipText &&
                      documentEditorRef.current &&
                      longPressMenu.selectionFrom !== undefined &&
                      longPressMenu.selectionTo !== undefined
                    ) {
                      documentEditorRef.current.replaceRange(
                        longPressMenu.selectionFrom,
                        longPressMenu.selectionTo,
                        clipText,
                      );
                      documentEditorRef.current.focus();
                    } else {
                      try {
                        document.execCommand('paste');
                      } catch {
                        onNotify(
                          settings.locale === 'zh-CN'
                            ? '无法读取剪贴板，请使用 Ctrl+V 粘贴'
                            : 'Clipboard read blocked; press Ctrl+V',
                        );
                      }
                    }
                    setLongPressMenu(null);
                  }}
                >
                  <ClipboardPaste size={12} />
                  <span>{settings.locale === 'zh-CN' ? '粘贴' : 'Paste'}</span>
                </button>
                <button
                  type="button"
                  className="arc-btn"
                  disabled={doc.isSealed}
                  style={{ height: 30, fontSize: 12, borderRadius: 999 }}
                  onClick={async () => {
                    onHaptic?.('selection');
                    if (doc.isSealed) return;
                    const text = longPressMenu.selectedText ?? '';
                    try {
                      if (text && typeof navigator !== 'undefined' && navigator.clipboard?.writeText) {
                        await navigator.clipboard.writeText(text);
                      }
                    } catch {
                      // ignore
                    }
                    if (
                      documentEditorRef.current &&
                      longPressMenu.selectionFrom !== undefined &&
                      longPressMenu.selectionTo !== undefined
                    ) {
                      documentEditorRef.current.replaceRange(
                        longPressMenu.selectionFrom,
                        longPressMenu.selectionTo,
                        '',
                      );
                      documentEditorRef.current.focus();
                    } else {
                      try {
                        document.execCommand('cut');
                      } catch {
                        // ignore
                      }
                    }
                    setLongPressMenu(null);
                  }}
                >
                  <Scissors size={12} />
                  <span>{settings.locale === 'zh-CN' ? '剪切' : 'Cut'}</span>
                </button>
                {onAddAnnotation && (
                  <button
                    type="button"
                    className="arc-btn"
                    style={{ height: 30, fontSize: 12, borderRadius: 999 }}
                    onClick={() => {
                      onHaptic?.('medium');
                      const from = longPressMenu.selectionFrom ?? selectionInfo?.from ?? 0;
                      const to = longPressMenu.selectionTo ?? selectionInfo?.to ?? from;
                      const orig = longPressMenu.selectedText ?? selectionInfo?.selectedText ?? '';
                      setLongPressMenu(null);
                      setPendingCommentDraft({
                        anchorStart: from,
                        anchorEnd: to,
                        originalText: orig,
                        commentText: '',
                      });
                    }}
                  >
                    <MessageSquarePlus size={12} />
                    <span>{settings.locale === 'zh-CN' ? '添加批注' : 'Add Note'}</span>
                  </button>
                )}
                {aiInlineEnabled &&
                  !doc.isSealed &&
                  longPressMenu.selectionFrom !== undefined &&
                  longPressMenu.selectionTo !== undefined &&
                  longPressMenu.selectionTo > longPressMenu.selectionFrom && (
                    <>
                      {capsuleCycleState && (
                        <button
                          type="button"
                          className="arc-btn arc-capsule-ai-expand-btn"
                          onClick={handleCycleSelectionScope}
                        >
                          <Expand size={12} />
                          <span>
                            {dict.annotations.inlineAi[getCycleActionLabelKey(capsuleCycleState.nextAction)]}
                          </span>
                        </button>
                      )}
                      <button
                        type="button"
                        className="arc-btn arc-btn-primary arc-capsule-ai-confirm-btn"
                        onClick={() => {
                          onHaptic?.('medium');
                          if (!capsulePromptExpanded) {
                            setCapsulePromptExpanded(true);
                            return;
                          }
                          void executeAiInlineGeneration({
                            targetFrom: longPressMenu.selectionFrom!,
                            targetTo: longPressMenu.selectionTo!,
                            userInstruction: capsuleInstruction,
                          });
                        }}
                      >
                        <Sparkles size={12} />
                        <span>
                          {capsulePromptExpanded
                            ? dict.annotations.inlineAi.startGenerate
                            : dict.annotations.inlineAi.confirm}
                        </span>
                      </button>
                    </>
                  )}
              </>
            )}
            <button
              type="button"
              className="arc-btn arc-btn-primary"
              style={{ height: 30, fontSize: 12, borderRadius: 999 }}
              onClick={() => {
                onHaptic?.('medium');
                if (longPressMenu.annotationId) {
                  setSelectedId(longPressMenu.annotationId);
                }
                onSetRevisionMode?.(!revisionMode);
                setLongPressMenu(null);
              }}
            >
              {revisionMode
                ? settings.locale === 'zh-CN'
                  ? '退出审阅模式'
                  : 'Exit Review Mode'
                : settings.locale === 'zh-CN'
                  ? '进入审阅模式'
                  : 'Enter Review Mode'}
            </button>
            {longPressMenu.annotationId && (
              <button
                type="button"
                className="arc-btn"
                style={{ height: 30, fontSize: 12, borderRadius: 999 }}
                onClick={() => {
                  onHaptic?.('selection');
                  setSelectedId(longPressMenu.annotationId);
                  setLongPressMenu(null);
                }}
              >
                {settings.locale === 'zh-CN' ? '选中批注' : 'Focus Note'}
              </button>
            )}
            {!doc.isSealed && (
              <button
                type="button"
                className={`arc-btn ${capsuleFormatOpen ? 'arc-btn-primary' : ''}`}
                style={{ height: 30, fontSize: 12, borderRadius: 999 }}
                aria-expanded={capsuleFormatOpen}
                onClick={() => {
                  onHaptic?.('selection');
                  setCapsuleFormatOpen((v) => !v);
                }}
              >
                <Type size={12} />
                <span>{settings.locale === 'zh-CN' ? '格式' : 'Format'}</span>
              </button>
            )}
            <button
              type="button"
              className={`arc-btn arc-capsule-pin-btn ${capsulePinned ? 'is-pinned' : ''}`}
              style={{ height: 30, width: 30, padding: 0, borderRadius: 999 }}
              aria-pressed={capsulePinned}
              aria-label={
                capsulePinned
                  ? settings.locale === 'zh-CN'
                    ? '取消钉住胶囊'
                    : 'Unpin capsule'
                  : settings.locale === 'zh-CN'
                    ? '钉住胶囊'
                    : 'Pin capsule'
              }
              title={
                settings.locale === 'zh-CN'
                  ? '钉住/取消钉住（悬浮时按 P 切换）'
                  : 'Pin/Unpin (press P while hovering)'
              }
              onClick={() => {
                onHaptic?.('light');
                setCapsulePinned((v) => !v);
              }}
            >
              {capsulePinned ? <PinOff size={13} /> : <Pin size={13} />}
            </button>
            {capsulePromptExpanded &&
              longPressMenu.hasSelection &&
              longPressMenu.selectionFrom !== undefined &&
              longPressMenu.selectionTo !== undefined && (
                <div className="arc-capsule-ai-prompt-row">
                  <Sparkles size={12} className="arc-capsule-ai-prompt-icon" />
                  <input
                    type="text"
                    autoFocus
                    className="arc-capsule-ai-prompt-input"
                    value={capsuleInstruction}
                    placeholder={dict.annotations.inlineAi.instructionPlaceholder}
                    onChange={(e) => setCapsuleInstruction(e.target.value)}
                    onKeyDown={(e) => {
                      if (e.key === 'Enter') {
                        e.preventDefault();
                        onHaptic?.('medium');
                        void executeAiInlineGeneration({
                          targetFrom: longPressMenu.selectionFrom!,
                          targetTo: longPressMenu.selectionTo!,
                          userInstruction: capsuleInstruction,
                        });
                      } else if (e.key === 'Escape') {
                        setCapsulePromptExpanded(false);
                      }
                    }}
                  />
                </div>
              )}
          </div>
        </div>
        );
      })(), document.body)}

      {pendingCommentDraft && (
        <div className="arc-bb-modal-backdrop" onClick={() => setPendingCommentDraft(null)}>
          <div className="arc-bb-modal" onClick={(e) => e.stopPropagation()}>
            <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: 8 }}>
              <strong style={{ fontSize: 14 }}>
                {settings.locale === 'zh-CN' ? '添加批注' : 'Add Annotation'}
              </strong>
              <button
                type="button"
                className="arc-btn"
                style={{ height: 26, padding: '0 8px' }}
                onClick={() => setPendingCommentDraft(null)}
              >
                <X size={13} />
              </button>
            </div>
            <div
              style={{
                fontSize: 12,
                color: 'var(--text-secondary)',
                padding: '6px 9px',
                borderRadius: 'var(--arc-radius-sm)',
                background: 'var(--bg-subtle)',
                borderLeft: '3px solid var(--accent)',
                marginBottom: 10,
                maxHeight: 80,
                overflowY: 'auto',
              }}
            >
              “{pendingCommentDraft.originalText}”
            </div>
            <textarea
              className="arc-input"
              rows={3}
              autoFocus
              placeholder={settings.locale === 'zh-CN' ? '输入批注内容…' : 'Enter annotation comment…'}
              value={pendingCommentDraft.commentText}
              onChange={(e) =>
                setPendingCommentDraft((prev) =>
                  prev ? { ...prev, commentText: e.target.value } : null,
                )
              }
              style={{ width: '100%', resize: 'vertical', marginBottom: 10 }}
            />
            <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
              <button
                type="button"
                className="arc-btn"
                onClick={() => setPendingCommentDraft(null)}
              >
                {settings.locale === 'zh-CN' ? '取消' : 'Cancel'}
              </button>
              <button
                type="button"
                className="arc-btn arc-btn-primary"
                disabled={!pendingCommentDraft.commentText.trim()}
                onClick={() => {
                  const createdId = onAddAnnotation?.({
                    anchorStart: pendingCommentDraft.anchorStart,
                    anchorEnd: pendingCommentDraft.anchorEnd,
                    originalText: pendingCommentDraft.originalText,
                    commentText: pendingCommentDraft.commentText.trim(),
                  });
                  if (typeof createdId === 'string') {
                    setSelectedId(createdId);
                  }
                  setPendingCommentDraft(null);
                }}
              >
                {settings.locale === 'zh-CN' ? '保存批注' : 'Save'}
              </button>
            </div>
          </div>
        </div>
      )}

      {useMobileSheets && !revisionMode && !isFullscreen && !doc.officePreview && (
        <MobileQuickFormatBar
          isZh={settings.locale === 'zh-CN'}
          keyboardDocked={keyboardOpen}
          showFormatCategories={keyboardOpen}
          readOnly={doc.isSealed}
          activeFormat={activeFormat}
          splitPreview={splitPreview}
          canUndo={canUndo}
          canRedo={canRedo}
          openAnnotationCount={openAnnotationCount}
          phrasebankActive={mobilePbSheetOpen}
          freeCursorDisabled={resolveFreeCursorDisabled({
            readOnly: doc.isSealed,
            inRevisionMode: false,
            splitPreview,
            isOfficePreview: Boolean(doc.officePreview),
          })}
          onFreeCursorStart={handleFreeCursorStart}
          onFreeCursorMove={handleFreeCursorMove}
          onFreeCursorEnd={handleFreeCursorEnd}
          onUndo={() => onUndo?.()}
          onRedo={() => onRedo?.()}
          onInsertSnippet={handleQuickInsert}
          onApplyFormat={handleQuickFormat}
          onToggleFormat={() =>
            onFormatChange?.(activeFormat === 'markdown' ? 'latex' : 'markdown')
          }
          onToggleSplitPreview={() => onToggleSplitPreview?.()}
          onOpenAnnotations={() => onSetRevisionMode?.(true)}
          onTogglePhrasebank={() => {
            if (!pbSettings.enabled) {
              onUpdatePhrasebankSettings({ enabled: true, collapsed: false });
            }
            onSetCapsuleDismissed(false);
            setMobilePbSheetOpen((v) => !v);
          }}
          onOpenDocumentLayout={
            onOpenDocumentLayout ? () => onOpenDocumentLayout({ tab: 'structure' }) : undefined
          }
          onOpenCameraScan={() => onOpenCameraScan?.()}
          onSaveMilestone={() => onSaveMilestone?.()}
          onHaptic={(p) => onHaptic?.(p)}
        />
      )}

      {typeof document !== 'undefined' &&
        splitLayoutMenu &&
        revisionMode &&
        !hideRevisionPane &&
        createPortal(
          <div
            ref={splitLayoutMenuRef}
            className="arc-revision-split-menu"
            role="menu"
            style={{
              left: Math.max(8, Math.min(splitLayoutMenu.x, window.innerWidth - 168)),
              top: Math.max(8, Math.min(splitLayoutMenu.y, window.innerHeight - 86)),
            }}
          >
            <button
              type="button"
              role="menuitemradio"
              aria-checked={isLandscapeSplit}
              className={`arc-revision-split-menu-item ${isLandscapeSplit ? 'is-active' : ''}`}
              onClick={() => {
                onHaptic?.('selection');
                setSplitLayoutOverride('left-right');
                try {
                  localStorage.setItem('arcvault_revision_split_layout_v1', 'left-right');
                } catch {
                  // ignore storage quota
                }
                setSplitLayoutMenu(null);
              }}
            >
              <span>{settings.locale === 'zh-CN' ? '左右分屏' : 'Left-Right Split'}</span>
              {isLandscapeSplit && <Check size={13} />}
            </button>
            <button
              type="button"
              role="menuitemradio"
              aria-checked={!isLandscapeSplit}
              className={`arc-revision-split-menu-item ${!isLandscapeSplit ? 'is-active' : ''}`}
              onClick={() => {
                onHaptic?.('selection');
                setSplitLayoutOverride('top-bottom');
                try {
                  localStorage.setItem('arcvault_revision_split_layout_v1', 'top-bottom');
                } catch {
                  // ignore storage quota
                }
                setSplitLayoutMenu(null);
              }}
            >
              <span>{settings.locale === 'zh-CN' ? '上下分屏' : 'Top-Bottom Split'}</span>
              {!isLandscapeSplit && <Check size={13} />}
            </button>
          </div>,
          document.body,
        )}

      {typeof document !== 'undefined' &&
        createPortal(
          <div ref={fakeCursorElRef} className="arc-free-cursor-caret" aria-hidden="true" />,
          document.body,
        )}
    </main>
  );
};
