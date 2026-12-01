import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  Check,
  Columns2,
  FileText,
  Layers,
  List,
  Plus,
  RotateCcw,
  Scissors,
  Trash2,
  X,
} from 'lucide-react';
import {
  createDefaultFooterSlot,
  createDefaultHeaderSlot,
  createDefaultMarginsMm,
  createDefaultSectionConfig,
  DEFAULT_SECTION_ID,
  ensureDocumentLayoutSidecar,
  extractDocumentHeadingsForToc,
  formatPageNumberSample,
  resolveEffectiveSlotWithPageNumber,
  scanDocumentStructureAnchors,
} from '../core/ooxml/documentLayoutEngine';
import type {
  ArchiveDocument,
  DocumentLayoutSidecar,
  DocumentSectionConfig,
  DocumentTocConfig,
  DocxSectionBreakType,
  HeaderFooterSlotConfig,
  PageNumberFormat,
  PageNumberPosition,
  PageOrientation,
  PagePaperSize,
  TocTabLeader,
} from '../types/archive';

export type DocumentLayoutTab = 'structure' | 'sections' | 'toc';

interface DocumentLayoutModalProps {
  isZh?: boolean;
  doc: ArchiveDocument;
  initialTab?: DocumentLayoutTab;
  initialSectionId?: string;
  initialTocId?: string;
  onUpdateLayoutSidecar: (sidecar: DocumentLayoutSidecar) => void;
  onInsertPageBreak: () => void;
  onInsertSectionBreak: (breakType?: DocxSectionBreakType) => string | undefined;
  onInsertToc: () => string | undefined;
  onDeleteAnchor: (fromOffset: number, toOffset: number) => void;
  onChangeSectionBreakType: (sectionId: string, nextType: DocxSectionBreakType) => void;
  onJumpToOffset?: (offset: number) => void;
  onClose: () => void;
}

export const DocumentLayoutModal: React.FC<DocumentLayoutModalProps> = ({
  isZh = true,
  doc,
  initialTab = 'structure',
  initialSectionId,
  initialTocId,
  onUpdateLayoutSidecar,
  onInsertPageBreak,
  onInsertSectionBreak,
  onInsertToc,
  onDeleteAnchor,
  onChangeSectionBreakType,
  onJumpToOffset,
  onClose,
}) => {
  const activeText = doc.activeFormat === 'markdown' ? doc.markdownText : doc.latexText;

  const ensured = useMemo(
    () => ensureDocumentLayoutSidecar(doc.layoutSidecar, activeText, isZh),
    [doc.layoutSidecar, activeText, isZh],
  );

  const [tab, setTab] = useState<DocumentLayoutTab>(initialTab);
  const [selectedSectionId, setSelectedSectionId] = useState<string>(
    initialSectionId || ensured.sections[0]?.id || DEFAULT_SECTION_ID,
  );
  const [selectedTocId, setSelectedTocId] = useState<string>(
    initialTocId || ensured.tocBlocks[0]?.id || '',
  );
  const [hfVariant, setHfVariant] = useState<'default' | 'first' | 'even'>('default');
  const [focusedSlot, setFocusedSlot] = useState<{
    kind: 'header' | 'footer';
    align: 'left' | 'center' | 'right';
  }>({ kind: 'header', align: 'center' });
  const slotInputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    if (initialTab) setTab(initialTab);
  }, [initialTab]);

  useEffect(() => {
    if (initialSectionId) setSelectedSectionId(initialSectionId);
  }, [initialSectionId]);

  useEffect(() => {
    if (initialTocId) setSelectedTocId(initialTocId);
  }, [initialTocId]);

  useEffect(() => {
    if (!ensured.sections.some((s) => s.id === selectedSectionId)) {
      setSelectedSectionId(ensured.sections[0]?.id || DEFAULT_SECTION_ID);
    }
  }, [ensured.sections, selectedSectionId]);

  useEffect(() => {
    if (ensured.tocBlocks.length > 0 && !ensured.tocBlocks.some((t) => t.id === selectedTocId)) {
      setSelectedTocId(ensured.tocBlocks[0].id);
    }
  }, [ensured.tocBlocks, selectedTocId]);

  const anchors = useMemo(() => scanDocumentStructureAnchors(activeText), [activeText]);
  const allHeadings = useMemo(
    () => extractDocumentHeadingsForToc(activeText, doc.activeFormat, 1, 6),
    [activeText, doc.activeFormat],
  );

  const activeSection =
    ensured.sections.find((s) => s.id === selectedSectionId) ??
    ensured.sections[0] ??
    createDefaultSectionConfig(DEFAULT_SECTION_ID);

  const activeToc =
    ensured.tocBlocks.find((t) => t.id === selectedTocId) ?? ensured.tocBlocks[0];

  const updateSection = (patch: Partial<DocumentSectionConfig>) => {
    const nextSections = ensured.sections.map((s) =>
      s.id === activeSection.id ? { ...s, ...patch, customized: true } : s,
    );
    onUpdateLayoutSidecar({ ...ensured, sections: nextSections });
  };

  const resetSectionToDefault = () => {
    const def = createDefaultSectionConfig(activeSection.id, {
      breakType: activeSection.breakType,
      customized: false,
    });
    const nextSections = ensured.sections.map((s) => (s.id === activeSection.id ? def : s));
    onUpdateLayoutSidecar({ ...ensured, sections: nextSections });
  };

  const updateToc = (patch: Partial<DocumentTocConfig>) => {
    if (!activeToc) return;
    const nextTocs = ensured.tocBlocks.map((t) =>
      t.id === activeToc.id ? { ...t, ...patch } : t,
    );
    onUpdateLayoutSidecar({ ...ensured, tocBlocks: nextTocs });
  };

  const getHfSlot = (kind: 'header' | 'footer'): HeaderFooterSlotConfig => {
    if (hfVariant === 'first') {
      return (
        (kind === 'header' ? activeSection.headerFirst : activeSection.footerFirst) ??
        (kind === 'header' ? createDefaultHeaderSlot() : createDefaultFooterSlot())
      );
    }
    if (hfVariant === 'even') {
      return (
        (kind === 'header' ? activeSection.headerEven : activeSection.footerEven) ??
        (kind === 'header' ? activeSection.headerDefault : activeSection.footerDefault)
      );
    }
    return kind === 'header' ? activeSection.headerDefault : activeSection.footerDefault;
  };

  const setHfSlot = (kind: 'header' | 'footer', patch: Partial<HeaderFooterSlotConfig>) => {
    const nextVal = { ...getHfSlot(kind), ...patch };
    if (hfVariant === 'first') {
      updateSection(kind === 'header' ? { headerFirst: nextVal } : { footerFirst: nextVal });
    } else if (hfVariant === 'even') {
      updateSection(kind === 'header' ? { headerEven: nextVal } : { footerEven: nextVal });
    } else {
      updateSection(kind === 'header' ? { headerDefault: nextVal } : { footerDefault: nextVal });
    }
  };

  const insertTokenIntoFocusedSlot = (token: string) => {
    const cur = getHfSlot(focusedSlot.kind);
    const prevVal = cur[focusedSlot.align] || '';
    const sep = prevVal && !prevVal.endsWith(' ') ? ' ' : '';
    setHfSlot(focusedSlot.kind, { [focusedSlot.align]: `${prevVal}${sep}${token}` });
  };

  const effHeader = resolveEffectiveSlotWithPageNumber('header', hfVariant, activeSection);
  const effFooter = resolveEffectiveSlotWithPageNumber('footer', hfVariant, activeSection);

  const renderSlotPreview = (slot: HeaderFooterSlotConfig) => {
    const samplePage = formatPageNumberSample(
      activeSection.pageNumber.format,
      activeSection.pageNumber.startAt,
    );
    const fmt = (txt: string) =>
      txt
        .replace(/\{PAGE\}/g, samplePage || '1')
        .replace(/\{NUMPAGES\}/g, '12')
        .replace(/\{TITLE\}/g, doc.title)
        .replace(/\{SECTION\}/g, activeSection.label || activeSection.id);
    return {
      left: fmt(slot.left),
      center: fmt(slot.center),
      right: fmt(slot.right),
    };
  };

  const hdrPreview = renderSlotPreview(effHeader);
  const ftrPreview = renderSlotPreview(effFooter);

  return (
    <div className="arc-modal-backdrop" onClick={onClose}>
      <div
        className="arc-modal"
        style={{ width: 'min(920px, 95vw)', maxHeight: '88vh' }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="arc-modal-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <Layers size={18} color="var(--accent)" />
            <h3 style={{ margin: 0 }}>
              {isZh ? '文档结构、分节与页眉页脚' : 'Document Layout, Sections & TOC'}
            </h3>
          </div>
          <button type="button" className="arc-btn arc-icon-btn" onClick={onClose} aria-label="Close">
            <X size={16} />
          </button>
        </div>

        <div
          style={{
            display: 'flex',
            gap: 6,
            padding: '10px 16px 0',
            borderBottom: '1px solid var(--border-subtle)',
          }}
        >
          {(
            [
              { id: 'structure', zh: '结构与插入', en: 'Structure', icon: Scissors },
              { id: 'sections', zh: '分节与页眉页脚', en: 'Sections & Headers', icon: Columns2 },
              { id: 'toc', zh: '目录配置', en: 'Table of Contents', icon: List },
            ] as const
          ).map((item) => {
            const Icon = item.icon;
            const active = tab === item.id;
            return (
              <button
                key={item.id}
                type="button"
                className={`arc-btn ${active ? 'arc-btn-primary' : ''}`}
                style={{
                  borderBottomLeftRadius: 0,
                  borderBottomRightRadius: 0,
                  height: 32,
                  fontSize: 12,
                }}
                onClick={() => setTab(item.id)}
              >
                <Icon size={13} />
                <span>{isZh ? item.zh : item.en}</span>
              </button>
            );
          })}
        </div>

        <div className="arc-modal-body" style={{ overflowY: 'auto', padding: 16 }}>
          {tab === 'structure' && (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
              <div
                style={{
                  display: 'flex',
                  flexWrap: 'wrap',
                  gap: 8,
                  padding: 12,
                  borderRadius: 'var(--arc-radius-sm)',
                  background: 'var(--bg-subtle)',
                  border: '1px solid var(--border-subtle)',
                }}
              >
                <button
                  type="button"
                  className="arc-btn arc-btn-primary"
                  disabled={doc.isSealed}
                  onClick={() => {
                    onInsertPageBreak();
                  }}
                >
                  <Plus size={14} />
                  <span>{isZh ? '插入分页符' : 'Insert Page Break'}</span>
                </button>
                <button
                  type="button"
                  className="arc-btn arc-btn-primary"
                  disabled={doc.isSealed}
                  onClick={() => {
                    const createdId = onInsertSectionBreak('nextPage');
                    if (createdId) {
                      setSelectedSectionId(createdId);
                      setTab('sections');
                    }
                  }}
                >
                  <Plus size={14} />
                  <span>{isZh ? '插入分节符 (下一页)' : 'Insert Section Break'}</span>
                </button>
                <button
                  type="button"
                  className="arc-btn arc-btn-primary"
                  disabled={doc.isSealed}
                  onClick={() => {
                    const createdId = onInsertToc();
                    if (createdId) {
                      setSelectedTocId(createdId);
                      setTab('toc');
                    }
                  }}
                >
                  <Plus size={14} />
                  <span>{isZh ? '插入自动目录' : 'Insert TOC'}</span>
                </button>
              </div>

              <div>
                <div style={{ fontSize: 12.5, fontWeight: 600, marginBottom: 8, color: 'var(--text-secondary)' }}>
                  {isZh ? '文档分节概览' : 'Document Sections'} ({ensured.sections.length})
                </div>
                <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                  {ensured.sections.map((sec, idx) => (
                    <div
                      key={sec.id}
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'space-between',
                        gap: 10,
                        padding: '8px 12px',
                        borderRadius: 'var(--arc-radius-sm)',
                        border: '1px solid var(--border-subtle)',
                        background: 'var(--bg-elevated)',
                      }}
                    >
                      <div style={{ display: 'flex', flexDirection: 'column', gap: 2 }}>
                        <strong style={{ fontSize: 12.5 }}>
                          {idx === 0
                            ? isZh
                              ? '默认起始节 (正文首节)'
                              : 'Default First Section'
                            : `${isZh ? '分节' : 'Section'} ${sec.id} (${sec.breakType})`}
                        </strong>
                        <span style={{ fontSize: 11, color: 'var(--text-muted)' }}>
                          {sec.paperSize} · {sec.orientation === 'landscape' ? (isZh ? '横向' : 'Landscape') : (isZh ? '纵向' : 'Portrait')} ·{' '}
                          {sec.linkToPrevious
                            ? isZh
                              ? '链接到前一节'
                              : 'Linked to Previous'
                            : isZh
                              ? '独立页眉页脚'
                              : 'Independent Header/Footer'}
                          {sec.customized ? (isZh ? ' · 已自定义' : ' · Customized') : ''}
                        </span>
                      </div>
                      <button
                        type="button"
                        className="arc-btn"
                        style={{ height: 28, fontSize: 11.5 }}
                        onClick={() => {
                          setSelectedSectionId(sec.id);
                          setTab('sections');
                        }}
                      >
                        {isZh ? '编辑版式与页眉页脚' : 'Configure'}
                      </button>
                    </div>
                  ))}
                </div>
              </div>

              <div>
                <div style={{ fontSize: 12.5, fontWeight: 600, marginBottom: 8, color: 'var(--text-secondary)' }}>
                  {isZh ? '正文结构标记锚点' : 'Structure Anchors in Body'} ({anchors.length})
                </div>
                {anchors.length === 0 ? (
                  <div style={{ fontSize: 12, color: 'var(--text-muted)', padding: '8px 0' }}>
                    {isZh
                      ? '当前正文暂无分页符、分节符或目录标记，可使用上方按钮一键插入。'
                      : 'No page breaks, section breaks, or TOC markers in body yet.'}
                  </div>
                ) : (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                    {anchors.map((a, idx) => (
                      <div
                        key={`${a.kind}-${a.fromOffset}-${idx}`}
                        style={{
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'space-between',
                          gap: 8,
                          padding: '7px 10px',
                          borderRadius: 'var(--arc-radius-sm)',
                          border: '1px solid var(--border-subtle)',
                          background: 'var(--bg-elevated)',
                          fontSize: 12,
                        }}
                      >
                        <div style={{ display: 'flex', alignItems: 'center', gap: 8, minWidth: 0 }}>
                          <FileText size={14} color="var(--accent)" />
                          <span style={{ fontWeight: 600 }}>
                            {a.kind === 'page-break'
                              ? isZh
                                ? '分页符'
                                : 'Page Break'
                              : a.kind === 'section-break'
                                ? `${isZh ? '分节符' : 'Section Break'} (${a.id ?? ''} · ${a.breakType ?? 'nextPage'})`
                                : `${isZh ? '目录' : 'TOC'} (${a.id ?? 'toc-1'})`}
                          </span>
                          <span style={{ color: 'var(--text-muted)', fontSize: 11 }}>
                            L{a.lineIndex + 1}
                          </span>
                        </div>
                        <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                          {onJumpToOffset && (
                            <button
                              type="button"
                              className="arc-btn"
                              style={{ height: 26, fontSize: 11 }}
                              onClick={() => {
                                onJumpToOffset(a.fromOffset);
                                onClose();
                              }}
                            >
                              {isZh ? '定位' : 'Jump'}
                            </button>
                          )}
                          {(a.kind === 'section-break' || a.kind === 'toc') && a.id && (
                            <button
                              type="button"
                              className="arc-btn"
                              style={{ height: 26, fontSize: 11 }}
                              onClick={() => {
                                if (a.kind === 'section-break') {
                                  setSelectedSectionId(a.id!);
                                  setTab('sections');
                                } else {
                                  setSelectedTocId(a.id!);
                                  setTab('toc');
                                }
                              }}
                            >
                              {isZh ? '设置' : 'Edit'}
                            </button>
                          )}
                          {!doc.isSealed && (
                            <button
                              type="button"
                              className="arc-btn"
                              style={{ height: 26, fontSize: 11, color: '#dc2626' }}
                              onClick={() => onDeleteAnchor(a.fromOffset, a.toOffset)}
                              aria-label="Delete anchor"
                            >
                              <Trash2 size={12} />
                            </button>
                          )}
                        </div>
                      </div>
                    ))}
                  </div>
                )}
              </div>
            </div>
          )}

          {tab === 'sections' && (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
              <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', justifyContent: 'space-between', gap: 8 }}>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                  {ensured.sections.map((s, idx) => (
                    <button
                      key={s.id}
                      type="button"
                      className={`arc-btn ${s.id === activeSection.id ? 'arc-btn-primary' : ''}`}
                      style={{ height: 28, fontSize: 11.5 }}
                      onClick={() => setSelectedSectionId(s.id)}
                    >
                      {idx === 0 ? (isZh ? '首节 (默认)' : 'First Section') : s.id}
                    </button>
                  ))}
                </div>
                <button
                  type="button"
                  className="arc-btn"
                  style={{ height: 28, fontSize: 11.5 }}
                  onClick={resetSectionToDefault}
                >
                  <RotateCcw size={12} />
                  <span>{isZh ? '恢复默认' : 'Reset'}</span>
                </button>
              </div>

              <div
                style={{
                  display: 'grid',
                  gridTemplateColumns: 'repeat(auto-fit, minmax(170px, 1fr))',
                  gap: 10,
                }}
              >
                {activeSection.id !== DEFAULT_SECTION_ID && (
                  <label style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 12 }}>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '分节类型' : 'Break Type'}</span>
                    <select
                      className="arc-input"
                      value={activeSection.breakType}
                      onChange={(e) => {
                        const bt = e.target.value as DocxSectionBreakType;
                        onChangeSectionBreakType(activeSection.id, bt);
                      }}
                    >
                      <option value="nextPage">{isZh ? '下一页 (nextPage)' : 'Next Page'}</option>
                      <option value="continuous">{isZh ? '连续 (continuous)' : 'Continuous'}</option>
                      <option value="oddPage">{isZh ? '奇数页 (oddPage)' : 'Odd Page'}</option>
                      <option value="evenPage">{isZh ? '偶数页 (evenPage)' : 'Even Page'}</option>
                    </select>
                  </label>
                )}

                <label style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 12 }}>
                  <span style={{ color: 'var(--text-muted)' }}>{isZh ? '纸张大小' : 'Paper Size'}</span>
                  <select
                    className="arc-input"
                    value={activeSection.paperSize}
                    onChange={(e) => updateSection({ paperSize: e.target.value as PagePaperSize })}
                  >
                    <option value="A4">A4 (210 × 297 mm)</option>
                    <option value="Letter">Letter (215.9 × 279.4 mm)</option>
                    <option value="B5">B5 (182 × 257 mm)</option>
                    <option value="custom">{isZh ? '自定义 (mm)' : 'Custom (mm)'}</option>
                  </select>
                </label>

                <label style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 12 }}>
                  <span style={{ color: 'var(--text-muted)' }}>{isZh ? '页面方向' : 'Orientation'}</span>
                  <select
                    className="arc-input"
                    value={activeSection.orientation}
                    onChange={(e) => updateSection({ orientation: e.target.value as PageOrientation })}
                  >
                    <option value="portrait">{isZh ? '纵向 (Portrait)' : 'Portrait'}</option>
                    <option value="landscape">{isZh ? '横向 (Landscape)' : 'Landscape'}</option>
                  </select>
                </label>

                {activeSection.paperSize === 'custom' && (
                  <>
                    <label style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 12 }}>
                      <span style={{ color: 'var(--text-muted)' }}>{isZh ? '纸张宽度 (mm)' : 'Width (mm)'}</span>
                      <input
                        type="number"
                        className="arc-input"
                        value={activeSection.customWidthMm ?? 210}
                        onChange={(e) => updateSection({ customWidthMm: Number(e.target.value) || 210 })}
                      />
                    </label>
                    <label style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 12 }}>
                      <span style={{ color: 'var(--text-muted)' }}>{isZh ? '纸张高度 (mm)' : 'Height (mm)'}</span>
                      <input
                        type="number"
                        className="arc-input"
                        value={activeSection.customHeightMm ?? 297}
                        onChange={(e) => updateSection({ customHeightMm: Number(e.target.value) || 297 })}
                      />
                    </label>
                  </>
                )}
              </div>

              <div
                style={{
                  display: 'grid',
                  gridTemplateColumns: 'repeat(auto-fit, minmax(95px, 1fr))',
                  gap: 8,
                }}
              >
                {(
                  [
                    { key: 'top', zh: '上边距(mm)', en: 'Top' },
                    { key: 'bottom', zh: '下边距(mm)', en: 'Bottom' },
                    { key: 'left', zh: '左边距(mm)', en: 'Left' },
                    { key: 'right', zh: '右边距(mm)', en: 'Right' },
                    { key: 'header', zh: '页眉距(mm)', en: 'Header' },
                    { key: 'footer', zh: '页脚距(mm)', en: 'Footer' },
                  ] as const
                ).map((mf) => (
                  <label key={mf.key} style={{ display: 'flex', flexDirection: 'column', gap: 3, fontSize: 11.5 }}>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? mf.zh : mf.en}</span>
                    <input
                      type="number"
                      step="0.5"
                      className="arc-input"
                      value={activeSection.marginsMm[mf.key] ?? createDefaultMarginsMm()[mf.key]}
                      onChange={(e) =>
                        updateSection({
                          marginsMm: {
                            ...activeSection.marginsMm,
                            [mf.key]: Math.max(0, Number(e.target.value) || 0),
                          },
                        })
                      }
                    />
                  </label>
                ))}
              </div>

              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 14, fontSize: 12.5 }}>
                {activeSection.id !== DEFAULT_SECTION_ID && (
                  <label style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                    <input
                      type="checkbox"
                      checked={activeSection.linkToPrevious}
                      onChange={(e) => updateSection({ linkToPrevious: e.target.checked })}
                    />
                    <span>{isZh ? '链接到前一节 (沿用页眉页脚)' : 'Link to Previous'}</span>
                  </label>
                )}
                <label style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                  <input
                    type="checkbox"
                    checked={activeSection.differentFirstPage}
                    onChange={(e) => updateSection({ differentFirstPage: e.target.checked })}
                  />
                  <span>{isZh ? '首页不同' : 'Different First Page'}</span>
                </label>
                <label style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                  <input
                    type="checkbox"
                    checked={activeSection.differentOddEven}
                    onChange={(e) => updateSection({ differentOddEven: e.target.checked })}
                  />
                  <span>{isZh ? '奇偶页不同' : 'Different Odd & Even'}</span>
                </label>
              </div>

              {(!activeSection.linkToPrevious || activeSection.id === DEFAULT_SECTION_ID) && (
                <div
                  style={{
                    padding: 12,
                    borderRadius: 'var(--arc-radius-sm)',
                    border: '1px solid var(--border-subtle)',
                    background: 'var(--bg-subtle)',
                    display: 'flex',
                    flexDirection: 'column',
                    gap: 10,
                  }}
                >
                  <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: 8 }}>
                    <div style={{ display: 'flex', gap: 6 }}>
                      <button
                        type="button"
                        className={`arc-btn ${hfVariant === 'default' ? 'arc-btn-primary' : ''}`}
                        style={{ height: 26, fontSize: 11 }}
                        onClick={() => setHfVariant('default')}
                      >
                        {isZh ? '默认页' : 'Default'}
                      </button>
                      {activeSection.differentFirstPage && (
                        <button
                          type="button"
                          className={`arc-btn ${hfVariant === 'first' ? 'arc-btn-primary' : ''}`}
                          style={{ height: 26, fontSize: 11 }}
                          onClick={() => setHfVariant('first')}
                        >
                          {isZh ? '首页' : 'First Page'}
                        </button>
                      )}
                      {activeSection.differentOddEven && (
                        <button
                          type="button"
                          className={`arc-btn ${hfVariant === 'even' ? 'arc-btn-primary' : ''}`}
                          style={{ height: 26, fontSize: 11 }}
                          onClick={() => setHfVariant('even')}
                        >
                          {isZh ? '偶数页' : 'Even Page'}
                        </button>
                      )}
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 4 }}>
                      {(['{PAGE}', '{NUMPAGES}', '{TITLE}', '{SECTION}'] as const).map((tok) => (
                        <button
                          key={tok}
                          type="button"
                          className="arc-btn"
                          style={{ height: 24, fontSize: 10.5, padding: '0 7px' }}
                          onClick={() => insertTokenIntoFocusedSlot(tok)}
                        >
                          + {tok}
                        </button>
                      ))}
                    </div>
                  </div>

                  {(['header', 'footer'] as const).map((kind) => {
                    const slot = getHfSlot(kind);
                    return (
                      <div key={kind} style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                          <strong style={{ fontSize: 12 }}>
                            {kind === 'header'
                              ? isZh
                                ? '页眉内容 (左 / 中 / 右)'
                                : 'Header (Left / Center / Right)'
                              : isZh
                                ? '页脚内容 (左 / 中 / 右)'
                                : 'Footer (Left / Center / Right)'}
                          </strong>
                          <label style={{ display: 'flex', alignItems: 'center', gap: 4, fontSize: 11.5 }}>
                            <input
                              type="checkbox"
                              checked={kind === 'header' ? slot.showRule !== false : slot.showRule === true}
                              onChange={(e) => setHfSlot(kind, { showRule: e.target.checked })}
                            />
                            <span>{isZh ? '分隔横线' : 'Rule Line'}</span>
                          </label>
                        </div>
                        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: 6 }}>
                          {(['left', 'center', 'right'] as const).map((align) => (
                            <input
                              key={align}
                              ref={
                                focusedSlot.kind === kind && focusedSlot.align === align
                                  ? slotInputRef
                                  : undefined
                              }
                              type="text"
                              className="arc-input"
                              placeholder={
                                align === 'left'
                                  ? isZh
                                    ? '左侧'
                                    : 'Left'
                                  : align === 'center'
                                    ? isZh
                                      ? '居中'
                                      : 'Center'
                                    : isZh
                                      ? '右侧'
                                      : 'Right'
                              }
                              value={slot[align]}
                              onFocus={() => setFocusedSlot({ kind, align })}
                              onChange={(e) => setHfSlot(kind, { [align]: e.target.value })}
                            />
                          ))}
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}

              <div
                style={{
                  padding: 12,
                  borderRadius: 'var(--arc-radius-sm)',
                  border: '1px solid var(--border-subtle)',
                  background: 'var(--bg-elevated)',
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 10,
                }}
              >
                <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: 8 }}>
                  <label style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 12.5, fontWeight: 600 }}>
                    <input
                      type="checkbox"
                      checked={activeSection.pageNumber.enabled}
                      onChange={(e) =>
                        updateSection({
                          pageNumber: { ...activeSection.pageNumber, enabled: e.target.checked },
                        })
                      }
                    />
                    <span>{isZh ? '启用本节页码' : 'Enable Page Numbers'}</span>
                  </label>
                  <label style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 12 }}>
                    <input
                      type="checkbox"
                      checked={activeSection.pageNumber.restartNumbering}
                      onChange={(e) =>
                        updateSection({
                          pageNumber: {
                            ...activeSection.pageNumber,
                            restartNumbering: e.target.checked,
                          },
                        })
                      }
                    />
                    <span>{isZh ? '本节重新编号' : 'Restart Numbering'}</span>
                  </label>
                </div>

                {activeSection.pageNumber.enabled && (
                  <div
                    style={{
                      display: 'grid',
                      gridTemplateColumns: 'repeat(auto-fit, minmax(150px, 1fr))',
                      gap: 8,
                    }}
                  >
                    <label style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 12 }}>
                      <span style={{ color: 'var(--text-muted)' }}>{isZh ? '页码格式' : 'Number Format'}</span>
                      <select
                        className="arc-input"
                        value={activeSection.pageNumber.format}
                        onChange={(e) =>
                          updateSection({
                            pageNumber: {
                              ...activeSection.pageNumber,
                              format: e.target.value as PageNumberFormat,
                            },
                          })
                        }
                      >
                        <option value="decimal">1, 2, 3 (Arabic)</option>
                        <option value="lowerRoman">i, ii, iii (Roman)</option>
                        <option value="upperRoman">I, II, III (Upper Roman)</option>
                        <option value="lowerLetter">a, b, c</option>
                        <option value="upperLetter">A, B, C</option>
                        <option value="none">{isZh ? '隐藏格式' : 'None'}</option>
                      </select>
                    </label>
                    <label style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 12 }}>
                      <span style={{ color: 'var(--text-muted)' }}>{isZh ? '页码位置' : 'Position'}</span>
                      <select
                        className="arc-input"
                        value={activeSection.pageNumber.position}
                        onChange={(e) =>
                          updateSection({
                            pageNumber: {
                              ...activeSection.pageNumber,
                              position: e.target.value as PageNumberPosition,
                            },
                          })
                        }
                      >
                        <option value="footer-center">{isZh ? '页脚居中' : 'Footer Center'}</option>
                        <option value="footer-right">{isZh ? '页脚右侧' : 'Footer Right'}</option>
                        <option value="footer-left">{isZh ? '页脚左侧' : 'Footer Left'}</option>
                        <option value="header-right">{isZh ? '页眉右侧' : 'Header Right'}</option>
                        <option value="header-center">{isZh ? '页眉居中' : 'Header Center'}</option>
                        <option value="custom">{isZh ? '仅按页眉页脚槽位' : 'Custom Slot Only'}</option>
                      </select>
                    </label>
                    {activeSection.pageNumber.restartNumbering && (
                      <label style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 12 }}>
                        <span style={{ color: 'var(--text-muted)' }}>{isZh ? '起始页码' : 'Start At'}</span>
                        <input
                          type="number"
                          min={0}
                          className="arc-input"
                          value={activeSection.pageNumber.startAt}
                          onChange={(e) =>
                            updateSection({
                              pageNumber: {
                                ...activeSection.pageNumber,
                                startAt: Math.max(0, Number(e.target.value) || 1),
                              },
                            })
                          }
                        />
                      </label>
                    )}
                    <label style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 12 }}>
                      <span style={{ color: 'var(--text-muted)' }}>{isZh ? '页码模板' : 'Template'}</span>
                      <input
                        type="text"
                        className="arc-input"
                        value={activeSection.pageNumber.template ?? '{PAGE}'}
                        onChange={(e) =>
                          updateSection({
                            pageNumber: {
                              ...activeSection.pageNumber,
                              template: e.target.value,
                            },
                          })
                        }
                      />
                    </label>
                  </div>
                )}

                {/* Mini page layout preview */}
                <div style={{ display: 'flex', justifyContent: 'center', paddingTop: 4 }}>
                  <div
                    style={{
                      width: activeSection.orientation === 'landscape' ? 280 : 210,
                      height: activeSection.orientation === 'landscape' ? 160 : 210,
                      padding: 12,
                      borderRadius: 6,
                      border: '1px solid var(--border-subtle)',
                      background: 'var(--bg-surface, #fff)',
                      boxShadow: '0 2px 8px rgba(0,0,0,0.06)',
                      display: 'flex',
                      flexDirection: 'column',
                      justifyContent: 'space-between',
                      fontSize: 9.5,
                      color: 'var(--text-muted)',
                    }}
                  >
                    <div
                      style={{
                        display: 'flex',
                        justifyContent: 'space-between',
                        paddingBottom: 4,
                        borderBottom:
                          (hdrPreview.left || hdrPreview.center || hdrPreview.right) &&
                          effHeader.showRule !== false
                            ? '1px solid var(--border-subtle)'
                            : 'none',
                      }}
                    >
                      <span>{hdrPreview.left}</span>
                      <span>{hdrPreview.center}</span>
                      <span>{hdrPreview.right}</span>
                    </div>
                    <div style={{ display: 'flex', flexDirection: 'column', gap: 4, opacity: 0.4 }}>
                      <div style={{ height: 5, width: '75%', background: 'currentColor', borderRadius: 2 }} />
                      <div style={{ height: 5, width: '92%', background: 'currentColor', borderRadius: 2 }} />
                      <div style={{ height: 5, width: '84%', background: 'currentColor', borderRadius: 2 }} />
                    </div>
                    <div
                      style={{
                        display: 'flex',
                        justifyContent: 'space-between',
                        paddingTop: 4,
                        borderTop:
                          (ftrPreview.left || ftrPreview.center || ftrPreview.right) &&
                          effFooter.showRule === true
                            ? '1px solid var(--border-subtle)'
                            : 'none',
                      }}
                    >
                      <span>{ftrPreview.left}</span>
                      <span>{ftrPreview.center}</span>
                      <span>{ftrPreview.right}</span>
                    </div>
                  </div>
                </div>
              </div>
            </div>
          )}

          {tab === 'toc' && (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
              {!activeToc ? (
                <div
                  style={{
                    padding: 20,
                    textAlign: 'center',
                    borderRadius: 'var(--arc-radius-sm)',
                    border: '1px dashed var(--border-subtle)',
                  }}
                >
                  <p style={{ margin: '0 0 12px', fontSize: 13, color: 'var(--text-secondary)' }}>
                    {isZh
                      ? '当前文档尚未插入目录锚点，点击下方按钮在光标处插入。'
                      : 'No TOC block in this document yet.'}
                  </p>
                  <button
                    type="button"
                    className="arc-btn arc-btn-primary"
                    disabled={doc.isSealed}
                    onClick={() => {
                      const id = onInsertToc();
                      if (id) setSelectedTocId(id);
                    }}
                  >
                    <Plus size={14} />
                    <span>{isZh ? '插入自动目录' : 'Insert TOC'}</span>
                  </button>
                </div>
              ) : (
                <>
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, alignItems: 'center', justifyContent: 'space-between' }}>
                    <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
                      {ensured.tocBlocks.map((t) => (
                        <button
                          key={t.id}
                          type="button"
                          className={`arc-btn ${t.id === activeToc.id ? 'arc-btn-primary' : ''}`}
                          style={{ height: 28, fontSize: 11.5 }}
                          onClick={() => setSelectedTocId(t.id)}
                        >
                          {t.id} · {t.title}
                        </button>
                      ))}
                    </div>
                    <button
                      type="button"
                      className="arc-btn"
                      style={{ height: 28, fontSize: 11.5 }}
                      disabled={doc.isSealed}
                      onClick={() => {
                        const id = onInsertToc();
                        if (id) setSelectedTocId(id);
                      }}
                    >
                      <Plus size={12} />
                      <span>{isZh ? '新增目录' : 'Add TOC'}</span>
                    </button>
                  </div>

                  <div
                    style={{
                      display: 'grid',
                      gridTemplateColumns: 'repeat(auto-fit, minmax(160px, 1fr))',
                      gap: 10,
                    }}
                  >
                    <label style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 12 }}>
                      <span style={{ color: 'var(--text-muted)' }}>{isZh ? '目录标题' : 'TOC Title'}</span>
                      <input
                        type="text"
                        className="arc-input"
                        value={activeToc.title}
                        onChange={(e) => updateToc({ title: e.target.value })}
                      />
                    </label>
                    <label style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 12 }}>
                      <span style={{ color: 'var(--text-muted)' }}>{isZh ? '起始层级' : 'Min Level'}</span>
                      <select
                        className="arc-input"
                        value={activeToc.minLevel}
                        onChange={(e) => {
                          const minLevel = Number(e.target.value);
                          updateToc({
                            minLevel,
                            maxLevel: Math.max(minLevel, activeToc.maxLevel),
                          });
                        }}
                      >
                        {[1, 2, 3, 4, 5, 6].map((lvl) => (
                          <option key={lvl} value={lvl}>
                            H{lvl}
                          </option>
                        ))}
                      </select>
                    </label>
                    <label style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 12 }}>
                      <span style={{ color: 'var(--text-muted)' }}>{isZh ? '最大层级' : 'Max Level'}</span>
                      <select
                        className="arc-input"
                        value={activeToc.maxLevel}
                        onChange={(e) => {
                          const maxLevel = Number(e.target.value);
                          updateToc({
                            maxLevel,
                            minLevel: Math.min(activeToc.minLevel, maxLevel),
                          });
                        }}
                      >
                        {[1, 2, 3, 4, 5, 6].map((lvl) => (
                          <option key={lvl} value={lvl}>
                            H{lvl}
                          </option>
                        ))}
                      </select>
                    </label>
                    <label style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 12 }}>
                      <span style={{ color: 'var(--text-muted)' }}>{isZh ? '前导符' : 'Tab Leader'}</span>
                      <select
                        className="arc-input"
                        value={activeToc.tabLeader ?? 'dot'}
                        onChange={(e) => updateToc({ tabLeader: e.target.value as TocTabLeader })}
                      >
                        <option value="dot">{isZh ? '圆点 (......)' : 'Dots'}</option>
                        <option value="hyphen">{isZh ? '短横线 (------)' : 'Hyphens'}</option>
                        <option value="underscore">{isZh ? '下划线 (______)' : 'Underscore'}</option>
                        <option value="none">{isZh ? '无' : 'None'}</option>
                      </select>
                    </label>
                  </div>

                  <div style={{ display: 'flex', gap: 16, fontSize: 12.5 }}>
                    <label style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                      <input
                        type="checkbox"
                        checked={activeToc.showPageNumbers}
                        onChange={(e) => updateToc({ showPageNumbers: e.target.checked })}
                      />
                      <span>{isZh ? '显示页码' : 'Show Page Numbers'}</span>
                    </label>
                    <label style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                      <input
                        type="checkbox"
                        checked={activeToc.hyperlinks}
                        onChange={(e) => updateToc({ hyperlinks: e.target.checked })}
                      />
                      <span>{isZh ? '启用目录超链接跳转' : 'Hyperlinks'}</span>
                    </label>
                  </div>

                  <div
                    style={{
                      padding: 12,
                      borderRadius: 'var(--arc-radius-sm)',
                      border: '1px solid var(--border-subtle)',
                      background: 'var(--bg-subtle)',
                    }}
                  >
                    <div style={{ fontSize: 12, fontWeight: 700, marginBottom: 8 }}>
                      {activeToc.title || (isZh ? '目录' : 'Table of Contents')} (H{activeToc.minLevel}–H{activeToc.maxLevel})
                    </div>
                    {allHeadings.filter(
                      (h) => h.level >= activeToc.minLevel && h.level <= activeToc.maxLevel,
                    ).length === 0 ? (
                      <div style={{ fontSize: 12, color: 'var(--text-muted)' }}>
                        {isZh
                          ? '当前范围内未检测到标题，Word 将在打开时自动更新 TOC 域。'
                          : 'No headings detected in range.'}
                      </div>
                    ) : (
                      <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
                        {allHeadings
                          .filter(
                            (h) => h.level >= activeToc.minLevel && h.level <= activeToc.maxLevel,
                          )
                          .map((h, i) => (
                            <div
                              key={`${h.offset}-${i}`}
                              style={{
                                display: 'flex',
                                alignItems: 'baseline',
                                gap: 6,
                                paddingLeft: Math.max(0, h.level - activeToc.minLevel) * 16,
                                fontSize: 12,
                              }}
                            >
                              <span>{h.text}</span>
                              <span
                                style={{
                                  flex: 1,
                                  borderBottom:
                                    activeToc.tabLeader === 'none'
                                      ? 'none'
                                      : activeToc.tabLeader === 'hyphen'
                                        ? '1px dashed var(--border-subtle)'
                                        : activeToc.tabLeader === 'underscore'
                                          ? '1px solid var(--border-subtle)'
                                          : '1px dotted var(--border-subtle)',
                                }}
                              />
                              {activeToc.showPageNumbers && (
                                <span style={{ fontSize: 11, color: 'var(--text-muted)' }}>
                                  {i + 1}
                                </span>
                              )}
                            </div>
                          ))}
                      </div>
                    )}
                  </div>
                </>
              )}
            </div>
          )}
        </div>

        <div className="arc-modal-footer">
          <button type="button" className="arc-btn arc-btn-primary" onClick={onClose}>
            <Check size={14} />
            <span>{isZh ? '完成' : 'Done'}</span>
          </button>
        </div>
      </div>
    </div>
  );
};
