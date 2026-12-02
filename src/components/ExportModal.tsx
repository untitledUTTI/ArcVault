import React, { useMemo, useState } from 'react';
import {
  BookOpen,
  CheckCircle2,
  ChevronDown,
  ChevronRight,
  Download,
  FileSpreadsheet,
  FileText,
  FolderOpen,
  Layers,
  Plus,
  Quote,
  RotateCcw,
  Search,
  ShieldCheck,
  Sparkles,
  X,
} from 'lucide-react';
import { isTauriRuntime, nativePickExportDirectory } from '../platform/bridge';
import { BUILTIN_LATEX_TEMPLATES } from '../core/ooxml/templateEngine';
import {
  analyzeLongQuotes,
  DEFAULT_LONG_QUOTE_CONFIG,
  extractDocumentTables,
  getAllTableStylePresets,
} from '../core/ooxml/tableQuoteEngine';
import { detectPaperLanguage } from '../core/ooxml/exportTypography';
import {
  analyzeWorkTitles,
  suggestWorkTitleStyle,
  type AiDetectedWorkTitle,
  type WorkTitleCandidate,
} from '../core/ooxml/exportWorkTitles';
import type {
  AiPrivacyPolicy,
  AppSettings,
  ArchiveDocument,
  CustomWorkTitleTerm,
  DocxCoreProperties,
  ExportCoverPolicy,
  ExportPaperLanguage,
  ExportTemplate,
  LongQuoteConfig,
  LongQuoteOverrideDecision,
  ResolvedPaperLanguage,
  TableStylePreset,
  WorkTitleExportDecision,
  WorkTitleFormatStyle,
  WorkTitleOverrideDecision,
} from '../types/archive';

export type ExportFormatMode = 'clean' | 'redline' | 'markdown' | 'latex';

interface ExportModalProps {
  isZh?: boolean;
  doc: ArchiveDocument;
  initialMode: ExportFormatMode;
  templates?: ExportTemplate[];
  tableStylePresets?: TableStylePreset[];
  longQuoteConfig?: LongQuoteConfig;
  lastExportDir?: string;
  onSelectExportDir: (dir: string | undefined) => void;
  onOpenTemplateManager?: () => void;
  onOpenTablePresetManager?: () => void;
  onOpenLongQuoteConfig?: () => void;
  onOpenDocumentLayout?: () => void;
  onUpdateDocExportOverrides?: (
    docId: string,
    patch: {
      tablePresetOverrides?: Record<string, string>;
      longQuoteOverrides?: Record<string, LongQuoteOverrideDecision>;
      exportPaperLanguage?: ExportPaperLanguage;
      workTitleOverrides?: Record<string, WorkTitleOverrideDecision>;
      customWorkTitles?: CustomWorkTitleTerm[];
    },
  ) => void;
  effectiveAiPolicy?: AiPrivacyPolicy;
  aiProvider?: AppSettings['aiProvider'];
  onAiDetectWorkTitles?: (paperLang: ResolvedPaperLanguage) => Promise<AiDetectedWorkTitle[]>;
  onConfirmExport: (opts: {
    mode: ExportFormatMode;
    filename: string;
    targetDir?: string;
    templateId?: string;
    coverPolicy?: ExportCoverPolicy;
    corePropertiesOverride?: DocxCoreProperties;
    tablePresetOverrides?: Record<string, string>;
    longQuoteOverrides?: Record<string, LongQuoteOverrideDecision>;
    paperLanguage?: ExportPaperLanguage;
    workTitleOverrides?: Record<string, WorkTitleOverrideDecision>;
    customWorkTitles?: CustomWorkTitleTerm[];
    workTitleDecisions?: WorkTitleExportDecision[];
  }) => Promise<void> | void;
  onClose: () => void;
}

function defaultStemFor(title: string, mode: ExportFormatMode): string {
  const clean = title.replace(/[\\/:*?"<>|]/g, '_').trim() || 'ArcVault_Document';
  if (mode === 'clean') return `${clean}_带原封面交付版`;
  if (mode === 'redline') return `${clean}_带修订红线版`;
  return clean;
}

function extForMode(mode: ExportFormatMode, isLatexZipBundle: boolean): string {
  if (mode === 'markdown') return '.md';
  if (mode === 'latex') return isLatexZipBundle ? '.zip' : '.tex';
  return '.docx';
}

export const ExportModal: React.FC<ExportModalProps> = ({
  isZh = true,
  doc,
  initialMode,
  templates = [],
  tableStylePresets = [],
  longQuoteConfig,
  lastExportDir,
  onSelectExportDir,
  onOpenTemplateManager,
  onOpenTablePresetManager,
  onOpenLongQuoteConfig,
  onOpenDocumentLayout,
  onUpdateDocExportOverrides,
  effectiveAiPolicy,
  aiProvider,
  onAiDetectWorkTitles,
  onConfirmExport,
  onClose,
}) => {
  const [step, setStep] = useState<'config' | 'quotes' | 'titles'>('config');
  const [mode, setMode] = useState<ExportFormatMode>(initialMode);
  const [stem, setStem] = useState<string>(() => defaultStemFor(doc.title, initialMode));
  const [dir, setDir] = useState<string>(lastExportDir ?? '');
  const [exporting, setExporting] = useState(false);

  const [tableOverrides, setTableOverrides] = useState<Record<string, string>>(
    () => ({ ...(doc.tablePresetOverrides ?? {}) }),
  );
  const [quoteOverrides, setQuoteOverrides] = useState<Record<string, LongQuoteOverrideDecision>>(
    () => ({ ...(doc.longQuoteOverrides ?? {}) }),
  );
  const [workTitleOverrides, setWorkTitleOverrides] = useState<
    Record<string, WorkTitleOverrideDecision>
  >(() => ({ ...(doc.workTitleOverrides ?? {}) }));
  const [customWorkTitles, setCustomWorkTitles] = useState<CustomWorkTitleTerm[]>(
    () => [...(doc.customWorkTitles ?? [])],
  );
  const [aiWorkTitles, setAiWorkTitles] = useState<AiDetectedWorkTitle[]>([]);
  const [aiScanningTitles, setAiScanningTitles] = useState(false);
  const [aiTitleStatus, setAiTitleStatus] = useState<string | null>(null);
  const [newTitleInput, setNewTitleInput] = useState('');
  const [newTitleStyle, setNewTitleStyle] = useState<WorkTitleFormatStyle>('guillemet');
  const [expandedTitleGroups, setExpandedTitleGroups] = useState<Record<string, boolean>>({});
  const [ignoredTitlesOpen, setIgnoredTitlesOpen] = useState(false);
  const [allParagraphsOpen, setAllParagraphsOpen] = useState(false);
  const [paraSearch, setParaSearch] = useState('');

  const allWordTemplates = useMemo(
    () => templates.filter((t) => t.kind === 'word'),
    [templates],
  );
  const allLatexTemplates = useMemo(
    () => [
      ...templates.filter((t) => t.kind === 'latex'),
      ...BUILTIN_LATEX_TEMPLATES.filter((b) => !templates.some((t) => t.id === b.id)),
    ],
    [templates],
  );
  const allTablePresets = useMemo(
    () => getAllTableStylePresets(tableStylePresets),
    [tableStylePresets],
  );

  const [selectedWordTplId, setSelectedWordTplId] = useState<string>(() => {
    if (
      doc.defaultExportTemplateId &&
      allWordTemplates.some((t) => t.id === doc.defaultExportTemplateId)
    ) {
      return doc.defaultExportTemplateId;
    }
    return '';
  });
  const [selectedLatexTplId, setSelectedLatexTplId] = useState<string>(() => {
    if (
      doc.defaultExportTemplateId &&
      allLatexTemplates.some((t) => t.id === doc.defaultExportTemplateId)
    ) {
      return doc.defaultExportTemplateId;
    }
    return '';
  });

  const selectedTemplate = useMemo(() => {
    if (mode === 'clean' || mode === 'redline') {
      return allWordTemplates.find((t) => t.id === selectedWordTplId);
    }
    if (mode === 'latex') {
      return allLatexTemplates.find((t) => t.id === selectedLatexTplId);
    }
    return undefined;
  }, [mode, allWordTemplates, selectedWordTplId, allLatexTemplates, selectedLatexTplId]);

  const [coverPolicy, setCoverPolicy] = useState<ExportCoverPolicy>(() =>
    doc.coverXmlNodes.length > 0 ? 'source-cover' : 'none',
  );
  const [paperLanguage, setPaperLanguage] = useState<ExportPaperLanguage>(
    () => doc.exportPaperLanguage ?? 'auto',
  );

  const [coreOpen, setCoreOpen] = useState(false);
  const [coreOverride, setCoreOverride] = useState<DocxCoreProperties>(() => ({
    title: doc.docCoreProperties?.title ?? doc.title,
    creator: doc.docCoreProperties?.creator ?? '',
    lastModifiedBy: doc.docCoreProperties?.lastModifiedBy ?? '',
    revision: doc.docCoreProperties?.revision ?? '',
    subject: doc.docCoreProperties?.subject ?? '',
    keywords: doc.docCoreProperties?.keywords ?? '',
  }));

  const activeBodyText = doc.activeFormat === 'markdown' ? doc.markdownText : doc.latexText;

  const detectedPaperLang = useMemo(
    () => detectPaperLanguage(activeBodyText, doc.activeFormat),
    [activeBodyText, doc.activeFormat],
  );
  const effectivePaperLang = paperLanguage === 'auto' ? detectedPaperLang : paperLanguage;

  const docTables = useMemo(
    () => extractDocumentTables(activeBodyText, doc.activeFormat),
    [activeBodyText, doc.activeFormat],
  );

  const effectiveLongQuoteConfig = longQuoteConfig ?? DEFAULT_LONG_QUOTE_CONFIG;

  const longQuoteAnalysis = useMemo(
    () =>
      analyzeLongQuotes({
        bodyText: activeBodyText,
        format: doc.activeFormat,
        config: effectiveLongQuoteConfig,
        styleSidecar: doc.styleSidecar,
        overrides: quoteOverrides,
      }),
    [activeBodyText, doc.activeFormat, effectiveLongQuoteConfig, doc.styleSidecar, quoteOverrides],
  );

  const workTitleAnalysis = useMemo(
    () =>
      analyzeWorkTitles({
        bodyText: activeBodyText,
        format: doc.activeFormat,
        paperLanguage: effectivePaperLang,
        overrides: workTitleOverrides,
        customTerms: customWorkTitles,
        aiCandidates: aiWorkTitles,
        styleSidecar: doc.styleSidecar,
      }),
    [
      activeBodyText,
      doc.activeFormat,
      effectivePaperLang,
      workTitleOverrides,
      customWorkTitles,
      aiWorkTitles,
      doc.styleSidecar,
    ],
  );

  const handleTemplateSelect = (nextId: string) => {
    if (mode === 'latex') {
      setSelectedLatexTplId(nextId);
      return;
    }
    setSelectedWordTplId(nextId);
    const tpl = allWordTemplates.find((t) => t.id === nextId);
    if (tpl?.word) {
      if (doc.coverXmlNodes.length === 0 && tpl.word.coverXmlNodes.length > 0) {
        setCoverPolicy('template-cover');
      }
      setCoreOverride((prev) => ({
        title: tpl.word?.coreProperties.title || prev.title || doc.title,
        creator: tpl.word?.coreProperties.creator || prev.creator || '',
        lastModifiedBy: tpl.word?.coreProperties.lastModifiedBy || prev.lastModifiedBy || '',
        revision: tpl.word?.coreProperties.revision || prev.revision || '',
        subject: tpl.word?.coreProperties.subject || prev.subject || '',
        keywords: tpl.word?.coreProperties.keywords || prev.keywords || '',
      }));
    }
  };

  const updateTableOverride = (key: string, presetId: string) => {
    const next = { ...tableOverrides };
    if (!presetId) {
      delete next[key];
    } else {
      next[key] = presetId;
    }
    setTableOverrides(next);
    onUpdateDocExportOverrides?.(doc.id, { tablePresetOverrides: next });
  };

  const applyPresetToAllTables = (presetId: string) => {
    const next: Record<string, string> = {};
    if (presetId) {
      for (const tbl of docTables) {
        next[tbl.key] = presetId;
      }
    }
    setTableOverrides(next);
    onUpdateDocExportOverrides?.(doc.id, { tablePresetOverrides: next });
  };

  const setQuoteDecision = (key: string, decision: LongQuoteOverrideDecision | null) => {
    const next = { ...quoteOverrides };
    if (!decision) {
      delete next[key];
    } else {
      next[key] = decision;
    }
    setQuoteOverrides(next);
    onUpdateDocExportOverrides?.(doc.id, { longQuoteOverrides: next });
  };

  const includeAllSuspected = () => {
    const next = { ...quoteOverrides };
    for (const item of longQuoteAnalysis.suspectedItems) {
      next[item.key] = 'include';
    }
    setQuoteOverrides(next);
    onUpdateDocExportOverrides?.(doc.id, { longQuoteOverrides: next });
  };

  const setWorkTitleActionForKeys = (
    keys: string[],
    decision: WorkTitleOverrideDecision | null,
  ) => {
    const next = { ...workTitleOverrides };
    for (const k of keys) {
      if (!decision) delete next[k];
      else next[k] = decision;
    }
    setWorkTitleOverrides(next);
    onUpdateDocExportOverrides?.(doc.id, { workTitleOverrides: next });
  };

  const includeAllSuspectedWorkTitles = () => {
    const next = { ...workTitleOverrides };
    for (const item of workTitleAnalysis.suspectedItems) {
      next[item.key] = item.suggestedStyle;
    }
    setWorkTitleOverrides(next);
    onUpdateDocExportOverrides?.(doc.id, { workTitleOverrides: next });
  };

  const handleAddCustomWorkTitle = () => {
    const trimmed = newTitleInput.trim();
    if (!trimmed) return;
    const existingIdx = customWorkTitles.findIndex((t) => t.text === trimmed);
    const nextList =
      existingIdx >= 0
        ? customWorkTitles.map((t, i) => (i === existingIdx ? { text: trimmed, style: newTitleStyle } : t))
        : [...customWorkTitles, { text: trimmed, style: newTitleStyle }];
    setCustomWorkTitles(nextList);
    setNewTitleInput('');
    onUpdateDocExportOverrides?.(doc.id, { customWorkTitles: nextList });
  };

  const handleRemoveCustomWorkTitle = (text: string) => {
    const nextList = customWorkTitles.filter((t) => t.text !== text);
    setCustomWorkTitles(nextList);
    onUpdateDocExportOverrides?.(doc.id, { customWorkTitles: nextList });
  };

  const handleRunAiDetectWorkTitles = async () => {
    if (!onAiDetectWorkTitles || aiScanningTitles) return;
    setAiScanningTitles(true);
    setAiTitleStatus(null);
    try {
      const detected = await onAiDetectWorkTitles(effectivePaperLang);
      setAiWorkTitles(detected);
      setAiTitleStatus(
        isZh
          ? detected.length > 0
            ? `AI 识别到 ${detected.length} 处候选字段`
            : 'AI 扫描完成，未发现额外需斜体/加书名号字段'
          : `AI found ${detected.length} item(s)`,
      );
    } catch (err) {
      setAiTitleStatus(err instanceof Error ? err.message : String(err));
    } finally {
      setAiScanningTitles(false);
    }
  };

  const isTauri = isTauriRuntime();
  const coverCount = doc.coverXmlNodes.length;
  const breakCount = doc.sectionBreaksSidecar?.length ?? 0;
  const isWordMode = mode === 'clean' || mode === 'redline';
  const isLatexZipBundle =
    mode === 'latex' && selectedTemplate?.latex?.mode === 'zip-bundle';
  const needsQuoteConfirmStep =
    (isWordMode || mode === 'latex') && effectiveLongQuoteConfig.enabled;

  const fullFilename = useMemo(
    () =>
      `${stem.replace(/[\\/:*?"<>|]/g, '_').trim() || 'export'}${extForMode(
        mode,
        isLatexZipBundle,
      )}`,
    [stem, mode, isLatexZipBundle],
  );

  const handleModeChange = (nextMode: ExportFormatMode) => {
    setMode(nextMode);
    setStem(defaultStemFor(doc.title, nextMode));
    if (nextMode === 'markdown' && step === 'quotes') {
      setStep('config');
    }
  };

  const handlePickDir = async () => {
    const picked = await nativePickExportDirectory(dir || undefined);
    if (picked) {
      setDir(picked);
      onSelectExportDir(picked);
    }
  };

  const handleSubmit = async () => {
    if (exporting) return;
    setExporting(true);
    try {
      const cleanedCore: DocxCoreProperties = {};
      for (const [k, v] of Object.entries(coreOverride) as Array<[keyof DocxCoreProperties, string | undefined]>) {
        if (v && v.trim()) cleanedCore[k] = v.trim();
      }
      await onConfirmExport({
        mode,
        filename: fullFilename,
        targetDir: dir.trim() || undefined,
        templateId: selectedTemplate?.id || undefined,
        coverPolicy: isWordMode ? coverPolicy : undefined,
        corePropertiesOverride: isWordMode ? cleanedCore : undefined,
        tablePresetOverrides: isWordMode ? tableOverrides : undefined,
        longQuoteOverrides: needsQuoteConfirmStep ? quoteOverrides : undefined,
        paperLanguage,
        workTitleOverrides,
        customWorkTitles,
        workTitleDecisions: workTitleAnalysis.effectiveDecisions,
      });
    } finally {
      setExporting(false);
    }
  };

  const modeOptions: Array<{ id: ExportFormatMode; zh: string; en: string; descZh: string; descEn: string }> = [
    {
      id: 'clean',
      zh: 'Word 交付版 (.docx)',
      en: 'Clean Word (.docx)',
      descZh: '支持原封面/模板混用、表格预设与长引用排版',
      descEn: 'Preserves cover, table presets & long quotes',
    },
    {
      id: 'redline',
      zh: 'Word 修订红线版 (.docx)',
      en: 'Redline Word (.docx)',
      descZh: '生成 Word 原生批注与增删追踪痕迹',
      descEn: 'Generates native Word track changes',
    },
    {
      id: 'markdown',
      zh: 'Markdown (.md)',
      en: 'Markdown (.md)',
      descZh: '含分页符与分节符锚点标记',
      descEn: 'Includes page & section break markers',
    },
    {
      id: 'latex',
      zh: 'LaTeX (.tex / .zip)',
      en: 'LaTeX (.tex / .zip)',
      descZh: '支持导言区/整包模板及长引用 quote 环境',
      descEn: 'Supports preamble/.cls bundle & quote env',
    },
  ];

  const tplCoverCount = selectedTemplate?.word?.coverXmlNodes.length ?? 0;
  const isCrossPackageMigration =
    isWordMode &&
    coverPolicy === 'source-cover' &&
    coverCount > 0 &&
    Boolean(selectedTemplate?.word?.baseDocxCasHash);

  const defaultTplPresetName = selectedTemplate?.word?.defaultTablePresetId
    ? allTablePresets.find((p) => p.id === selectedTemplate.word?.defaultTablePresetId)?.name
    : undefined;

  const excludedAutoMatched = longQuoteAnalysis.otherItems.filter(
    (item) => item.baseCategory === 'matched' && item.overrideDecision === 'exclude',
  );
  const searchableOtherItems = longQuoteAnalysis.otherItems.filter((item) => {
    if (!paraSearch.trim()) return true;
    return item.plainText.toLowerCase().includes(paraSearch.trim().toLowerCase());
  });

  const activeTemplateHasQuote = Boolean(
    isWordMode &&
      effectiveLongQuoteConfig.preferTemplateStyle &&
      selectedTemplate?.word?.roleStyles.longQuote,
  );

  interface GroupedWorkTitle {
    text: string;
    items: WorkTitleCandidate[];
    keys: string[];
    uniformAction: WorkTitleOverrideDecision | 'mixed';
    suggestedStyle: WorkTitleFormatStyle;
    reasons: string[];
  }

  const groupTitleCandidates = (items: WorkTitleCandidate[]): GroupedWorkTitle[] => {
    const byText = new Map<string, WorkTitleCandidate[]>();
    for (const it of items) {
      const arr = byText.get(it.text) ?? [];
      arr.push(it);
      byText.set(it.text, arr);
    }
    return Array.from(byText.entries()).map(([text, list]) => {
      const actions = new Set(list.map((i) => i.effectiveAction));
      const uniformAction: WorkTitleOverrideDecision | 'mixed' =
        actions.size === 1 ? list[0].effectiveAction : 'mixed';
      const reasons = Array.from(new Set(list.map((i) => i.reasonLabel)));
      return {
        text,
        items: list,
        keys: list.map((i) => i.key),
        uniformAction,
        suggestedStyle: list[0]?.suggestedStyle ?? suggestWorkTitleStyle(text),
        reasons,
      };
    });
  };

  const groupedRecommendedTitles = groupTitleCandidates(workTitleAnalysis.recommendedItems);
  const groupedSuspectedTitles = groupTitleCandidates(workTitleAnalysis.suspectedItems);
  const groupedIgnoredTitles = groupTitleCandidates(workTitleAnalysis.ignoredRecommendedItems);
  const titlesStepNumber = needsQuoteConfirmStep ? 3 : 2;

  return (
    <div className="arc-modal-backdrop" onClick={onClose}>
      <div
        className="arc-modal"
        style={{ maxWidth: 660, width: 'min(95vw, 660px)' }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="arc-modal-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <Download size={18} color="var(--accent)" />
            <strong>{isZh ? '导出文档与样式确认' : 'Export Document & Style Review'}</strong>
          </div>
          <button type="button" className="arc-btn" onClick={onClose}>
            <X size={14} />
          </button>
        </div>

        {/* Step Indicator */}
        <div
          style={{
            display: 'flex',
            gap: 6,
            padding: '8px 16px 0',
          }}
        >
          <button
            type="button"
            className={`arc-btn ${step === 'config' ? 'arc-btn-primary' : ''}`}
            style={{ flex: 1, height: 30, fontSize: 11.5 }}
            onClick={() => setStep('config')}
          >
            {isZh ? '1. 格式与逐表' : '1. Format'}
          </button>
          {needsQuoteConfirmStep && (
            <button
              type="button"
              className={`arc-btn ${step === 'quotes' ? 'arc-btn-primary' : ''}`}
              style={{ flex: 1, height: 30, fontSize: 11.5 }}
              onClick={() => setStep('quotes')}
            >
              <Quote size={12} />
              <span>
                {isZh
                  ? `2. 长引用 (${longQuoteAnalysis.matchedItems.length}/${longQuoteAnalysis.suspectedItems.length})`
                  : `2. Quotes (${longQuoteAnalysis.matchedItems.length})`}
              </span>
            </button>
          )}
          <button
            type="button"
            className={`arc-btn ${step === 'titles' ? 'arc-btn-primary' : ''}`}
            style={{ flex: 1, height: 30, fontSize: 11.5 }}
            onClick={() => setStep('titles')}
          >
            <BookOpen size={12} />
            <span>
              {isZh
                ? `${titlesStepNumber}. 书名号/斜体 (${workTitleAnalysis.recommendedItems.length} · ${workTitleAnalysis.suspectedItems.length}疑)`
                : `${titlesStepNumber}. Titles/Italics (${workTitleAnalysis.recommendedItems.length})`}
            </span>
          </button>
        </div>

        <div
          className="arc-modal-body"
          style={{ display: 'flex', flexDirection: 'column', gap: 12, maxHeight: '72vh', overflowY: 'auto' }}
        >
          {step === 'config' ? (
            <>
              <div
                style={{
                  display: 'flex',
                  alignItems: 'center',
                  gap: 8,
                  flexWrap: 'wrap',
                  padding: '8px 10px',
                  borderRadius: 'var(--arc-radius-sm)',
                  background: 'var(--bg-subtle)',
                  fontSize: 12.5,
                }}
              >
                <ShieldCheck size={15} color={coverCount > 0 ? '#16a34a' : 'var(--text-muted)'} />
                <span>
                  {coverCount > 0
                    ? isZh
                      ? `已无损封存原文档封面（${coverCount} 个 XML 节点）`
                      : `Original cover sealed losslessly (${coverCount} XML blocks)`
                    : isZh
                      ? '当前文档无独立封面包（将直接导出正文）'
                      : 'No sealed cover blocks (body will export directly)'}
                </span>
                {breakCount > 0 && (
                  <span className="arc-badge" style={{ marginLeft: 'auto' }}>
                    {isZh ? `${breakCount} 处分节符已保留` : `${breakCount} section break(s)`}
                  </span>
                )}
              </div>

              {(isWordMode || mode === 'latex') && (
                <div
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                    gap: 8,
                    padding: '6px 10px',
                    borderRadius: 'var(--arc-radius-sm)',
                    border: '1px solid var(--border-subtle)',
                    background: 'var(--bg-elevated)',
                    fontSize: 12,
                  }}
                >
                  <div style={{ display: 'flex', alignItems: 'center', gap: 6, color: 'var(--text-secondary)' }}>
                    <Layers size={14} color="var(--accent)" />
                    <span>
                      {isZh
                        ? `文档结构：${doc.layoutSidecar?.sections.length ?? 1} 节（${doc.layoutSidecar?.sections.filter((s) => s.customized).length ?? 0} 节已自定义版式）· ${doc.layoutSidecar?.tocBlocks.length ?? 0} 个目录`
                        : `Layout: ${doc.layoutSidecar?.sections.length ?? 1} section(s) · ${doc.layoutSidecar?.tocBlocks.length ?? 0} TOC(s)`}
                    </span>
                  </div>
                  {onOpenDocumentLayout && (
                    <button
                      type="button"
                      className="arc-btn"
                      style={{ height: 24, fontSize: 11, padding: '0 8px' }}
                      onClick={() => onOpenDocumentLayout()}
                    >
                      {isZh ? '编辑版式' : 'Edit Layout'}
                    </button>
                  )}
                </div>
              )}

              <div>
                <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--text-secondary)', marginBottom: 6 }}>
                  {isZh ? '导出格式' : 'Export Format'}
                </div>
                <div style={{ display: 'grid', gridTemplateColumns: 'repeat(2, minmax(0, 1fr))', gap: 8 }}>
                  {modeOptions.map((opt) => {
                    const active = mode === opt.id;
                    return (
                      <button
                        key={opt.id}
                        type="button"
                        onClick={() => handleModeChange(opt.id)}
                        style={{
                          textAlign: 'left',
                          padding: '8px 10px',
                          borderRadius: 'var(--arc-radius-sm)',
                          border: `1.5px solid ${active ? 'var(--accent)' : 'var(--border-subtle)'}`,
                          background: active ? 'var(--accent-soft)' : 'var(--bg-surface)',
                          cursor: 'pointer',
                          display: 'flex',
                          flexDirection: 'column',
                          gap: 2,
                        }}
                      >
                        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 4 }}>
                          <span style={{ fontSize: 12.5, fontWeight: 600, color: 'var(--text-primary)' }}>
                            {isZh ? opt.zh : opt.en}
                          </span>
                          {active && <CheckCircle2 size={14} color="var(--accent)" />}
                        </div>
                        <span style={{ fontSize: 11, color: 'var(--text-muted)' }}>
                          {isZh ? opt.descZh : opt.descEn}
                        </span>
                      </button>
                    );
                  })}
                </div>
              </div>

              {/* Export Template Picker */}
              {(isWordMode || mode === 'latex') && (
                <div>
                  <div
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      marginBottom: 6,
                    }}
                  >
                    <span style={{ fontSize: 12, fontWeight: 600, color: 'var(--text-secondary)' }}>
                      {isWordMode
                        ? isZh
                          ? '导出样式模板 (Word .docx)'
                          : 'Word Export Template'
                        : isZh
                          ? 'LaTeX 导出模板 (.tex / .zip)'
                          : 'LaTeX Export Template'}
                    </span>
                    {onOpenTemplateManager && (
                      <button
                        type="button"
                        className="arc-btn"
                        style={{ height: 24, fontSize: 11, padding: '0 8px' }}
                        onClick={onOpenTemplateManager}
                      >
                        <Layers size={12} />
                        <span>{isZh ? '管理 / 导入模板' : 'Manage Templates'}</span>
                      </button>
                    )}
                  </div>
                  <select
                    className="arc-input"
                    style={{ width: '100%' }}
                    value={isWordMode ? selectedWordTplId : selectedLatexTplId}
                    onChange={(e) => handleTemplateSelect(e.target.value)}
                  >
                    <option value="">
                      {isWordMode
                        ? isZh
                          ? '沿用原文档自带样式（不使用外部模板）'
                          : 'Use source document styles (no external template)'
                        : isZh
                          ? '仅导出正文 LaTeX（不套用导言区模板）'
                          : 'Raw body LaTeX only (no preamble template)'}
                    </option>
                    {(isWordMode ? allWordTemplates : allLatexTemplates).map((tpl) => (
                      <option key={tpl.id} value={tpl.id}>
                        {tpl.name}
                        {tpl.kind === 'latex' && tpl.latex?.mode === 'zip-bundle' ? ' [.zip 整包]' : ''}
                        {tpl.isBuiltin ? (isZh ? ' (内置)' : ' (Built-in)') : ''}
                      </option>
                    ))}
                  </select>
                </div>
              )}

              {/* Paper Language & Smart-Quote / Typography Selector for All Exports */}
              <div>
                <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--text-secondary)', marginBottom: 6 }}>
                  {isZh ? '论文语言与排版规范' : 'Paper Language & Typography'}
                </div>
                <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, minmax(0, 1fr))', gap: 6 }}>
                  {(
                    [
                      {
                        id: 'auto' as ExportPaperLanguage,
                        zh: `自动识别 (${detectedPaperLang === 'en' ? '英文' : '中文'})`,
                        en: `Auto (${detectedPaperLang === 'en' ? 'English' : 'Chinese'})`,
                      },
                      {
                        id: 'zh' as ExportPaperLanguage,
                        zh: '中文论文',
                        en: 'Chinese',
                      },
                      {
                        id: 'en' as ExportPaperLanguage,
                        zh: '英文论文',
                        en: 'English',
                      },
                    ]
                  ).map((opt) => {
                    const active = paperLanguage === opt.id;
                    return (
                      <button
                        key={opt.id}
                        type="button"
                        className={`arc-btn ${active ? 'arc-btn-primary' : ''}`}
                        style={{ fontSize: 11.5, height: 30 }}
                        onClick={() => {
                          setPaperLanguage(opt.id);
                          onUpdateDocExportOverrides?.(doc.id, { exportPaperLanguage: opt.id });
                        }}
                      >
                        {isZh ? opt.zh : opt.en}
                      </button>
                    );
                  })}
                </div>
                <div style={{ fontSize: 11, color: 'var(--text-muted)', marginTop: 4, lineHeight: 1.45 }}>
                  {effectivePaperLang === 'en'
                    ? isZh
                      ? '英文模式：摘要开头的「关键词： / Keywords: 」将自动加粗；书名与外文术语默认建议斜体（可在下一步二次确认）。Word 导出中弯引号强制使用半角西文字体，注音字母匹配模板西文字体。'
                      : 'English mode: "Keywords: / 关键词：" labels are bolded automatically; book titles default to italics (confirmed in next step). Word exports lock curly quotes & accented Latin letters to Western font.'
                    : isZh
                      ? '中文模式：摘要开头的「关键词： / Keywords: 」将自动加粗；中文书名默认建议《书名号》、外文著作建议斜体（可在下一步二次确认）。Word 导出中注音字母匹配模板西文字体。'
                      : 'Chinese mode: "关键词： / Keywords: " labels are bolded automatically; Chinese works default to 《guillemets》 and Western works to italics (confirmed in next step).'}
                </div>
              </div>

              {/* Per-Table Style Preset Selector for Word Exports */}
              {isWordMode && docTables.length > 0 && (
                <div
                  style={{
                    border: '1px solid var(--border-subtle)',
                    borderRadius: 'var(--arc-radius-sm)',
                    padding: '9px 10px',
                    display: 'flex',
                    flexDirection: 'column',
                    gap: 8,
                    background: 'var(--bg-subtle)',
                  }}
                >
                  <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 6, flexWrap: 'wrap' }}>
                    <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 12, fontWeight: 600 }}>
                      <FileSpreadsheet size={14} color="var(--accent)" />
                      <span>
                        {isZh
                          ? `逐表样式选择（检测到 ${docTables.length} 个表格，选择将随文档记住）`
                          : `Per-Table Style (${docTables.length} tables)`}
                      </span>
                    </div>
                    <div style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
                      <select
                        className="arc-input"
                        style={{ height: 26, fontSize: 11, width: 'auto' }}
                        value=""
                        onChange={(e) => {
                          if (e.target.value === '__reset__') applyPresetToAllTables('');
                          else if (e.target.value) applyPresetToAllTables(e.target.value);
                        }}
                      >
                        <option value="">{isZh ? '全部套用…' : 'Apply to all…'}</option>
                        <option value="__reset__">{isZh ? '恢复跟随默认' : 'Reset all'}</option>
                        {allTablePresets.map((p) => (
                          <option key={p.id} value={p.id}>
                            {p.name}
                          </option>
                        ))}
                      </select>
                      {onOpenTablePresetManager && (
                        <button
                          type="button"
                          className="arc-btn"
                          style={{ height: 26, fontSize: 11, padding: '0 8px' }}
                          onClick={onOpenTablePresetManager}
                        >
                          {isZh ? '管理预设' : 'Presets'}
                        </button>
                      )}
                    </div>
                  </div>
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 6, maxHeight: 150, overflowY: 'auto' }}>
                    {docTables.map((tbl) => (
                      <div
                        key={tbl.key}
                        style={{
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'space-between',
                          gap: 8,
                          padding: '5px 8px',
                          borderRadius: 'var(--arc-radius-sm)',
                          background: 'var(--bg-surface)',
                          border: '1px solid var(--border-subtle)',
                          fontSize: 11.5,
                        }}
                      >
                        <div style={{ minWidth: 0, flex: 1 }}>
                          <div style={{ fontWeight: 600 }}>
                            {isZh ? `表格 ${tbl.tableIndex + 1}` : `Table ${tbl.tableIndex + 1}`} ({tbl.rowCount}×{tbl.colCount})
                          </div>
                          <div style={{ fontSize: 10.5, color: 'var(--text-muted)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                            {tbl.headerPreview}
                          </div>
                        </div>
                        <select
                          className="arc-input"
                          style={{ width: 200, height: 28, fontSize: 11.5 }}
                          value={tableOverrides[tbl.key] ?? ''}
                          onChange={(e) => updateTableOverride(tbl.key, e.target.value)}
                        >
                          <option value="">
                            {defaultTplPresetName
                              ? isZh
                                ? `跟随模板默认 (${defaultTplPresetName})`
                                : `Template (${defaultTplPresetName})`
                              : isZh
                                ? '跟随模板/原文档默认'
                                : 'Follow Default'}
                          </option>
                          <option value="__source__">
                            {isZh ? '强制保留原文档表格样式' : 'Keep Source Table XML'}
                          </option>
                          {allTablePresets.map((p) => (
                            <option key={p.id} value={p.id}>
                              {p.name}
                            </option>
                          ))}
                        </select>
                      </div>
                    ))}
                  </div>
                </div>
              )}

              {/* 3-way Cover Policy Switcher for Word Export */}
              {isWordMode && (
                <div>
                  <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--text-secondary)', marginBottom: 6 }}>
                    {isZh ? '封面策略（默认优先保留原文档封面）' : 'Cover Policy'}
                  </div>
                  <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, minmax(0, 1fr))', gap: 6 }}>
                    {(
                      [
                        {
                          id: 'source-cover' as ExportCoverPolicy,
                          zh: `原文档封面 (${coverCount})`,
                          en: `Source Cover (${coverCount})`,
                          disabled: coverCount === 0,
                        },
                        {
                          id: 'template-cover' as ExportCoverPolicy,
                          zh: `模板封面 (${tplCoverCount})`,
                          en: `Template Cover (${tplCoverCount})`,
                          disabled: tplCoverCount === 0,
                        },
                        {
                          id: 'none' as ExportCoverPolicy,
                          zh: '无封面',
                          en: 'No Cover',
                          disabled: false,
                        },
                      ]
                    ).map((opt) => {
                      const active = coverPolicy === opt.id;
                      return (
                        <button
                          key={opt.id}
                          type="button"
                          disabled={opt.disabled}
                          className={`arc-btn ${active ? 'arc-btn-primary' : ''}`}
                          style={{
                            fontSize: 11.5,
                            height: 30,
                            opacity: opt.disabled ? 0.45 : 1,
                          }}
                          onClick={() => setCoverPolicy(opt.id)}
                        >
                          {isZh ? opt.zh : opt.en}
                        </button>
                      );
                    })}
                  </div>
                  {isCrossPackageMigration && (
                    <div style={{ fontSize: 11, color: 'var(--accent)', marginTop: 4 }}>
                      {isZh
                        ? '已开启跨包资源无损迁移：原封面图片、关系与样式将自动重映射并拼回目标模板包，正文使用模板样式。'
                        : 'Cross-package migration active: source cover media/rels/styles merge safely into template package.'}
                    </div>
                  )}
                </div>
              )}

              {/* Collapsible core.xml metadata micro-editor */}
              {isWordMode && (
                <div
                  style={{
                    border: '1px solid var(--border-subtle)',
                    borderRadius: 'var(--arc-radius-sm)',
                    padding: '7px 10px',
                  }}
                >
                  <button
                    type="button"
                    onClick={() => setCoreOpen((v) => !v)}
                    style={{
                      width: '100%',
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      background: 'transparent',
                      border: 'none',
                      padding: 0,
                      cursor: 'pointer',
                      color: 'var(--text-secondary)',
                      fontSize: 12,
                      fontWeight: 600,
                    }}
                  >
                    <span>{isZh ? 'Word 文件属性微调 (core.xml 作者/修订号等)' : 'Word File Properties (core.xml)'}</span>
                    {coreOpen ? <ChevronDown size={14} /> : <ChevronRight size={14} />}
                  </button>
                  {coreOpen && (
                    <div style={{ display: 'grid', gridTemplateColumns: 'repeat(2, minmax(0, 1fr))', gap: 6, marginTop: 8, fontSize: 11.5 }}>
                      <input
                        type="text"
                        className="arc-input"
                        value={coreOverride.title ?? ''}
                        onChange={(e) => setCoreOverride((p) => ({ ...p, title: e.target.value }))}
                        placeholder={isZh ? '标题 (title)' : 'Title'}
                      />
                      <input
                        type="text"
                        className="arc-input"
                        value={coreOverride.creator ?? ''}
                        onChange={(e) => setCoreOverride((p) => ({ ...p, creator: e.target.value }))}
                        placeholder={isZh ? '作者 (creator)' : 'Author'}
                      />
                      <input
                        type="text"
                        className="arc-input"
                        value={coreOverride.lastModifiedBy ?? ''}
                        onChange={(e) =>
                          setCoreOverride((p) => ({ ...p, lastModifiedBy: e.target.value }))
                        }
                        placeholder={isZh ? '最后修改者 (lastModifiedBy)' : 'Last Modified By'}
                      />
                      <input
                        type="text"
                        className="arc-input"
                        value={coreOverride.revision ?? ''}
                        onChange={(e) => setCoreOverride((p) => ({ ...p, revision: e.target.value }))}
                        placeholder={isZh ? '修订号 (revision)' : 'Revision'}
                      />
                      <input
                        type="text"
                        className="arc-input"
                        value={coreOverride.subject ?? ''}
                        onChange={(e) => setCoreOverride((p) => ({ ...p, subject: e.target.value }))}
                        placeholder={isZh ? '主题 (subject)' : 'Subject'}
                      />
                      <input
                        type="text"
                        className="arc-input"
                        value={coreOverride.keywords ?? ''}
                        onChange={(e) => setCoreOverride((p) => ({ ...p, keywords: e.target.value }))}
                        placeholder={isZh ? '关键词 (keywords)' : 'Keywords'}
                      />
                    </div>
                  )}
                </div>
              )}

              <div>
                <label style={{ display: 'block', fontSize: 12, fontWeight: 600, color: 'var(--text-secondary)', marginBottom: 6 }}>
                  {isZh ? '导出文件名' : 'Output Filename'}
                </label>
                <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                  <FileText size={15} color="var(--text-muted)" />
                  <input
                    type="text"
                    className="arc-input"
                    value={stem}
                    onChange={(e) => setStem(e.target.value)}
                    style={{ flex: 1 }}
                  />
                  <span className="arc-badge">{extForMode(mode, isLatexZipBundle)}</span>
                </div>
              </div>

              <div>
                <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--text-secondary)', marginBottom: 6 }}>
                  {isZh ? '导出目录' : 'Export Directory'}
                </div>
                <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                  <input
                    type="text"
                    className="arc-input"
                    readOnly
                    value={
                      dir ||
                      (isTauri
                        ? isZh
                          ? '未指定目录（点击右侧选择，或使用浏览器下载）'
                          : 'Not set (pick folder on the right, or default download)'
                        : isZh
                          ? '浏览器默认下载目录（可点击右侧授权本地目录）'
                          : 'Browser default Downloads (or grant folder access)')
                    }
                    style={{ flex: 1, fontSize: 12, color: dir ? 'var(--text-primary)' : 'var(--text-muted)' }}
                  />
                  <button type="button" className="arc-btn" onClick={handlePickDir}>
                    <FolderOpen size={14} />
                    <span>{isZh ? '选择目录' : 'Choose'}</span>
                  </button>
                  {dir && (
                    <button
                      type="button"
                      className="arc-btn"
                      title={isZh ? '清除已选目录' : 'Clear directory'}
                      onClick={() => {
                        setDir('');
                        onSelectExportDir(undefined);
                      }}
                    >
                      <X size={13} />
                    </button>
                  )}
                </div>
              </div>
            </>
          ) : step === 'quotes' ? (
            /* Step 2: Mandatory Long Quote Confirmation Preview Flow */
            <>
              <div
                style={{
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'space-between',
                  gap: 8,
                  padding: '8px 10px',
                  borderRadius: 'var(--arc-radius-sm)',
                  background: 'var(--bg-subtle)',
                  fontSize: 12,
                }}
              >
                <div style={{ display: 'flex', alignItems: 'center', gap: 8, flex: 1 }}>
                  <Quote size={15} color="var(--accent)" />
                  <span>
                    {mode === 'latex'
                      ? isZh
                        ? '已确认段落将自动包裹为 \\begin{quote}...\\end{quote} 导出'
                        : 'Confirmed quotes export wrapped in \\begin{quote}...\\end{quote}'
                      : activeTemplateHasQuote
                        ? isZh
                          ? `当前使用模板「${selectedTemplate?.name}」的长引用样式`
                          : `Using template "${selectedTemplate?.name}" quote style`
                        : isZh
                          ? `当前使用全局长引用样式（${effectiveLongQuoteConfig.style.fontEastAsia ?? '楷体'} · 左缩进 ${effectiveLongQuoteConfig.style.leftIndentTwips ?? 720} twips）`
                          : 'Using global ArcLongQuote style'}
                  </span>
                </div>
                {onOpenLongQuoteConfig && (
                  <button
                    type="button"
                    className="arc-btn"
                    style={{ height: 26, fontSize: 11 }}
                    onClick={onOpenLongQuoteConfig}
                  >
                    {isZh ? '配置样式/规则' : 'Configure'}
                  </button>
                )}
              </div>

              {/* Group 1: Matched Long Quotes */}
              <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                  <strong style={{ fontSize: 12.5, color: '#16a34a' }}>
                    {isZh
                      ? `已命中长引用（${longQuoteAnalysis.matchedItems.length} 段）`
                      : `Matched Long Quotes (${longQuoteAnalysis.matchedItems.length})`}
                  </strong>
                </div>
                {longQuoteAnalysis.matchedItems.length === 0 ? (
                  <div style={{ fontSize: 11.5, color: 'var(--text-muted)', padding: '6px 0' }}>
                    {isZh
                      ? '暂无已命中长引用，可从下方「疑似候选」或「全文段落」中勾选加入。'
                      : 'No confirmed long quotes yet.'}
                  </div>
                ) : (
                  longQuoteAnalysis.matchedItems.map((item) => (
                    <div
                      key={item.key}
                      style={{
                        padding: '8px 10px',
                        borderRadius: 'var(--arc-radius-sm)',
                        border: '1px solid rgba(22, 163, 74, 0.35)',
                        background: 'rgba(22, 163, 74, 0.06)',
                        display: 'flex',
                        alignItems: 'flex-start',
                        justifyContent: 'space-between',
                        gap: 8,
                        fontSize: 12,
                      }}
                    >
                      <div style={{ flex: 1, minWidth: 0 }}>
                        <div style={{ display: 'flex', gap: 6, alignItems: 'center', marginBottom: 3 }}>
                          <span className="arc-badge" style={{ fontSize: 10 }}>
                            {item.reasonLabel}
                          </span>
                          <span style={{ fontSize: 10.5, color: 'var(--text-muted)' }}>
                            #{item.blockIndex + 1}
                          </span>
                        </div>
                        <div style={{ lineHeight: 1.5, color: 'var(--text-primary)' }}>{item.excerpt}</div>
                      </div>
                      <button
                        type="button"
                        className="arc-btn"
                        style={{ height: 26, fontSize: 11, flexShrink: 0 }}
                        onClick={() =>
                          setQuoteDecision(
                            item.key,
                            item.baseCategory === 'matched' ? 'exclude' : null,
                          )
                        }
                      >
                        {isZh ? '取消误用' : 'Exclude'}
                      </button>
                    </div>
                  ))
                )}

                {excludedAutoMatched.length > 0 && (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 4, marginTop: 2 }}>
                    <div style={{ fontSize: 11, color: 'var(--text-muted)' }}>
                      {isZh
                        ? `已手动取消的自动命中 (${excludedAutoMatched.length})`
                        : `Excluded auto-matches (${excludedAutoMatched.length})`}
                    </div>
                    {excludedAutoMatched.map((item) => (
                      <div
                        key={item.key}
                        style={{
                          padding: '6px 10px',
                          borderRadius: 'var(--arc-radius-sm)',
                          border: '1px dashed var(--border-subtle)',
                          opacity: 0.72,
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'space-between',
                          gap: 8,
                          fontSize: 11.5,
                        }}
                      >
                        <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap', flex: 1 }}>
                          {item.excerpt}
                        </span>
                        <button
                          type="button"
                          className="arc-btn"
                          style={{ height: 24, fontSize: 10.5 }}
                          onClick={() => setQuoteDecision(item.key, null)}
                        >
                          <RotateCcw size={11} />
                          <span>{isZh ? '恢复' : 'Restore'}</span>
                        </button>
                      </div>
                    ))}
                  </div>
                )}
              </div>

              {/* Group 2: Suspected Candidates */}
              <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                  <strong style={{ fontSize: 12.5, color: '#d97706' }}>
                    {isZh
                      ? `疑似长引用候选（${longQuoteAnalysis.suspectedItems.length} 段）`
                      : `Suspected Candidates (${longQuoteAnalysis.suspectedItems.length})`}
                  </strong>
                  {longQuoteAnalysis.suspectedItems.length > 0 && (
                    <button
                      type="button"
                      className="arc-btn"
                      style={{ height: 24, fontSize: 11 }}
                      onClick={includeAllSuspected}
                    >
                      <Sparkles size={11} />
                      <span>{isZh ? '全部加入' : 'Include All'}</span>
                    </button>
                  )}
                </div>
                {longQuoteAnalysis.suspectedItems.length === 0 ? (
                  <div style={{ fontSize: 11.5, color: 'var(--text-muted)' }}>
                    {isZh ? '未检测到疑似未标注的长引用段落。' : 'No suspected candidates detected.'}
                  </div>
                ) : (
                  longQuoteAnalysis.suspectedItems.map((item) => (
                    <div
                      key={item.key}
                      style={{
                        padding: '8px 10px',
                        borderRadius: 'var(--arc-radius-sm)',
                        border: '1px solid rgba(217, 119, 6, 0.35)',
                        background: 'rgba(217, 119, 6, 0.06)',
                        display: 'flex',
                        alignItems: 'flex-start',
                        justifyContent: 'space-between',
                        gap: 8,
                        fontSize: 12,
                      }}
                    >
                      <div style={{ flex: 1, minWidth: 0 }}>
                        <div style={{ display: 'flex', gap: 6, alignItems: 'center', marginBottom: 3 }}>
                          <span className="arc-badge" style={{ fontSize: 10 }}>
                            {item.reasonLabel}
                          </span>
                          <span style={{ fontSize: 10.5, color: 'var(--text-muted)' }}>
                            #{item.blockIndex + 1}
                          </span>
                        </div>
                        <div style={{ lineHeight: 1.5 }}>{item.excerpt}</div>
                      </div>
                      <button
                        type="button"
                        className="arc-btn arc-btn-primary"
                        style={{ height: 26, fontSize: 11, flexShrink: 0 }}
                        onClick={() => setQuoteDecision(item.key, 'include')}
                      >
                        {isZh ? '一键加入' : 'Include'}
                      </button>
                    </div>
                  ))
                )}
              </div>

              {/* Group 3: Expand All Paragraphs for Manual Selection */}
              <div
                style={{
                  border: '1px solid var(--border-subtle)',
                  borderRadius: 'var(--arc-radius-sm)',
                  padding: '8px 10px',
                }}
              >
                <button
                  type="button"
                  onClick={() => setAllParagraphsOpen((v) => !v)}
                  style={{
                    width: '100%',
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                    background: 'transparent',
                    border: 'none',
                    padding: 0,
                    cursor: 'pointer',
                    color: 'var(--text-secondary)',
                    fontSize: 12,
                    fontWeight: 600,
                  }}
                >
                  <span>
                    {isZh
                      ? `展开全文其余段落手动补选（${longQuoteAnalysis.otherItems.length} 段）`
                      : `All Other Paragraphs (${longQuoteAnalysis.otherItems.length})`}
                  </span>
                  {allParagraphsOpen ? <ChevronDown size={14} /> : <ChevronRight size={14} />}
                </button>
                {allParagraphsOpen && (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 6, marginTop: 8 }}>
                    <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                      <Search size={13} color="var(--text-muted)" />
                      <input
                        type="text"
                        className="arc-input"
                        style={{ flex: 1, height: 28, fontSize: 11.5 }}
                        value={paraSearch}
                        onChange={(e) => setParaSearch(e.target.value)}
                        placeholder={isZh ? '搜索段落内容…' : 'Search paragraphs…'}
                      />
                    </div>
                    <div style={{ display: 'flex', flexDirection: 'column', gap: 4, maxHeight: 190, overflowY: 'auto' }}>
                      {searchableOtherItems.map((item) => (
                        <label
                          key={item.key}
                          style={{
                            display: 'flex',
                            alignItems: 'flex-start',
                            gap: 8,
                            padding: '5px 8px',
                            borderRadius: 'var(--arc-radius-sm)',
                            background: 'var(--bg-subtle)',
                            fontSize: 11.5,
                            cursor: 'pointer',
                          }}
                        >
                          <input
                            type="checkbox"
                            checked={false}
                            onChange={() => setQuoteDecision(item.key, 'include')}
                            style={{ marginTop: 2 }}
                          />
                          <div style={{ flex: 1, minWidth: 0 }}>
                            <div style={{ color: 'var(--text-muted)', fontSize: 10.5 }}>
                              #{item.blockIndex + 1} · {item.charCount}字
                            </div>
                            <div style={{ lineHeight: 1.45 }}>{item.excerpt}</div>
                          </div>
                        </label>
                      ))}
                    </div>
                  </div>
                )}
              </div>
            </>
          ) : (
            /* Step 3: Intelligent Work-Title (Book / Italic / Guillemet) Confirmation Flow */
            <>
              <div
                style={{
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'space-between',
                  gap: 8,
                  padding: '8px 10px',
                  borderRadius: 'var(--arc-radius-sm)',
                  background: 'var(--bg-subtle)',
                  fontSize: 12,
                }}
              >
                <div style={{ display: 'flex', alignItems: 'center', gap: 8, flex: 1 }}>
                  <BookOpen size={15} color="var(--accent)" />
                  <span style={{ lineHeight: 1.45 }}>
                    {isZh
                      ? '已排除封面内容；摘要「关键词：/ Keywords: 」将自动加粗。请二次确认正文/参考文献中需加《书名号》或斜体的字段：'
                      : 'Cover excluded; abstract "Keywords: / 关键词：" auto-bolded. Confirm body/reference titles for 《guillemets》 or italics:'}
                  </span>
                </div>
                {onAiDetectWorkTitles && (
                  <button
                    type="button"
                    className="arc-btn"
                    style={{ height: 28, fontSize: 11.5, flexShrink: 0 }}
                    disabled={aiScanningTitles || effectiveAiPolicy === 'disabled'}
                    title={
                      effectiveAiPolicy === 'disabled'
                        ? isZh
                          ? '当前文档已禁用 AI 访问'
                          : 'AI access disabled for this document'
                        : undefined
                    }
                    onClick={handleRunAiDetectWorkTitles}
                  >
                    <Sparkles size={12} />
                    <span>
                      {aiScanningTitles
                        ? isZh
                          ? 'AI 识别中…'
                          : 'Scanning…'
                        : aiProvider === 'offline-smart'
                          ? isZh
                            ? 'AI 深度识别 (离线)'
                            : 'AI Scan (Offline)'
                          : isZh
                            ? 'AI 深度识别'
                            : 'AI Deep Scan'}
                    </span>
                  </button>
                )}
              </div>

              {aiTitleStatus && (
                <div style={{ fontSize: 11.5, color: 'var(--accent)', padding: '0 2px' }}>
                  {aiTitleStatus}
                </div>
              )}

              {/* Manual Add Custom Work Title */}
              <div
                style={{
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 6,
                  padding: '8px 10px',
                  borderRadius: 'var(--arc-radius-sm)',
                  border: '1px solid var(--border-subtle)',
                  background: 'var(--bg-elevated)',
                }}
              >
                <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                  <input
                    type="text"
                    className="arc-input"
                    style={{ flex: 1, height: 30, fontSize: 12 }}
                    value={newTitleInput}
                    onChange={(e) => {
                      const val = e.target.value;
                      setNewTitleInput(val);
                      if (val.trim()) {
                        setNewTitleStyle(suggestWorkTitleStyle(val));
                      }
                    }}
                    onKeyDown={(e) => {
                      if (e.key === 'Enter') {
                        e.preventDefault();
                        handleAddCustomWorkTitle();
                      }
                    }}
                    placeholder={
                      isZh
                        ? '手动补充书籍名、期刊名或需斜体字段（如：存在与时间 / Being and Time）…'
                        : 'Add book/journal title or term to format…'
                    }
                  />
                  <select
                    className="arc-input"
                    style={{ width: 112, height: 30, fontSize: 11.5 }}
                    value={newTitleStyle}
                    onChange={(e) => setNewTitleStyle(e.target.value as WorkTitleFormatStyle)}
                  >
                    <option value="guillemet">{isZh ? '《书名号》' : '《Guillemet》'}</option>
                    <option value="italic">{isZh ? '斜体 (Italic)' : 'Italic'}</option>
                  </select>
                  <button
                    type="button"
                    className="arc-btn arc-btn-primary"
                    style={{ height: 30, fontSize: 11.5 }}
                    disabled={!newTitleInput.trim()}
                    onClick={handleAddCustomWorkTitle}
                  >
                    <Plus size={12} />
                    <span>{isZh ? '添加' : 'Add'}</span>
                  </button>
                </div>
                {customWorkTitles.length > 0 && (
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                    {customWorkTitles.map((term) => (
                      <span
                        key={term.text}
                        className="arc-badge"
                        style={{ display: 'inline-flex', alignItems: 'center', gap: 5, fontSize: 11 }}
                      >
                        <span>
                          {term.style === 'guillemet' ? `《${term.text}》` : <i>{term.text}</i>}
                        </span>
                        <button
                          type="button"
                          onClick={() => handleRemoveCustomWorkTitle(term.text)}
                          style={{
                            background: 'transparent',
                            border: 'none',
                            padding: 0,
                            cursor: 'pointer',
                            color: 'inherit',
                            display: 'inline-flex',
                          }}
                          title={isZh ? '移除' : 'Remove'}
                        >
                          <X size={11} />
                        </button>
                      </span>
                    ))}
                  </div>
                )}
              </div>

              {/* Group 1: Confirmed / Recommended to Format */}
              <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                <strong style={{ fontSize: 12.5, color: '#16a34a' }}>
                  {isZh
                    ? `已确认待格式化（${groupedRecommendedTitles.length} 项 · 共 ${workTitleAnalysis.recommendedItems.length} 处）`
                    : `Confirmed to Format (${groupedRecommendedTitles.length} terms / ${workTitleAnalysis.recommendedItems.length} occurrences)`}
                </strong>
                {groupedRecommendedTitles.length === 0 ? (
                  <div style={{ fontSize: 11.5, color: 'var(--text-muted)', padding: '4px 0' }}>
                    {isZh
                      ? '未检测到需要额外处理的未格式化书名或斜体字段，可直接导出或从下方「疑似候选」/「手动补充」添加。'
                      : 'No unformatted titles detected. You may add terms manually above or confirm suspected items below.'}
                  </div>
                ) : (
                  groupedRecommendedTitles.map((grp) => {
                    const groupKey = `rec_${grp.text}`;
                    const expanded = Boolean(expandedTitleGroups[groupKey]);
                    const first = grp.items[0];
                    return (
                      <div
                        key={groupKey}
                        style={{
                          padding: '8px 10px',
                          borderRadius: 'var(--arc-radius-sm)',
                          border: '1px solid rgba(22, 163, 74, 0.35)',
                          background: 'rgba(22, 163, 74, 0.06)',
                          display: 'flex',
                          flexDirection: 'column',
                          gap: 6,
                          fontSize: 12,
                        }}
                      >
                        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8, flexWrap: 'wrap' }}>
                          <div style={{ display: 'flex', alignItems: 'center', gap: 6, flexWrap: 'wrap', minWidth: 0, flex: 1 }}>
                            <strong style={{ fontSize: 12.5 }}>
                              {grp.uniformAction === 'guillemet' ? (
                                `《${grp.text}》`
                              ) : grp.uniformAction === 'italic' ? (
                                <i>{grp.text}</i>
                              ) : (
                                grp.text
                              )}
                            </strong>
                            <span className="arc-badge" style={{ fontSize: 10 }}>
                              {grp.reasons.join(' / ')}
                            </span>
                            {grp.items.length > 1 && (
                              <span className="arc-badge" style={{ fontSize: 10 }}>
                                {isZh ? `共 ${grp.items.length} 处` : `${grp.items.length}x`}
                              </span>
                            )}
                          </div>
                          <div style={{ display: 'flex', gap: 4, flexShrink: 0 }}>
                            <button
                              type="button"
                              className={`arc-btn ${grp.uniformAction === 'italic' ? 'arc-btn-primary' : ''}`}
                              style={{ height: 24, fontSize: 11, padding: '0 8px' }}
                              onClick={() => setWorkTitleActionForKeys(grp.keys, 'italic')}
                            >
                              {isZh ? '斜体' : 'Italic'}
                            </button>
                            <button
                              type="button"
                              className={`arc-btn ${grp.uniformAction === 'guillemet' ? 'arc-btn-primary' : ''}`}
                              style={{ height: 24, fontSize: 11, padding: '0 8px' }}
                              onClick={() => setWorkTitleActionForKeys(grp.keys, 'guillemet')}
                            >
                              {isZh ? '《书名号》' : '《》'}
                            </button>
                            <button
                              type="button"
                              className="arc-btn"
                              style={{ height: 24, fontSize: 11, padding: '0 8px' }}
                              onClick={() => setWorkTitleActionForKeys(grp.keys, 'ignore')}
                            >
                              {isZh ? '忽略' : 'Ignore'}
                            </button>
                          </div>
                        </div>

                        <div style={{ fontSize: 11.5, color: 'var(--text-secondary)', lineHeight: 1.45 }}>
                          #{first.blockIndex + 1} · {first.excerpt}
                        </div>

                        {grp.items.length > 1 && (
                          <div>
                            <button
                              type="button"
                              onClick={() =>
                                setExpandedTitleGroups((p) => ({ ...p, [groupKey]: !p[groupKey] }))
                              }
                              style={{
                                background: 'transparent',
                                border: 'none',
                                padding: 0,
                                cursor: 'pointer',
                                fontSize: 11,
                                color: 'var(--accent)',
                                display: 'inline-flex',
                                alignItems: 'center',
                                gap: 4,
                              }}
                            >
                              {expanded ? <ChevronDown size={12} /> : <ChevronRight size={12} />}
                              <span>
                                {expanded
                                  ? isZh
                                    ? '收起全部出现位置'
                                    : 'Hide occurrences'
                                  : isZh
                                    ? `展开全部 ${grp.items.length} 处逐一调整`
                                    : `Inspect ${grp.items.length} occurrences`}
                              </span>
                            </button>
                            {expanded && (
                              <div style={{ display: 'flex', flexDirection: 'column', gap: 4, marginTop: 6 }}>
                                {grp.items.map((occ) => (
                                  <div
                                    key={occ.key}
                                    style={{
                                      display: 'flex',
                                      alignItems: 'center',
                                      justifyContent: 'space-between',
                                      gap: 6,
                                      padding: '4px 6px',
                                      borderRadius: 'var(--arc-radius-sm)',
                                      background: 'var(--bg-surface)',
                                      fontSize: 11,
                                    }}
                                  >
                                    <span style={{ flex: 1, minWidth: 0 }}>
                                      #{occ.blockIndex + 1} · {occ.excerpt}
                                    </span>
                                    <div style={{ display: 'flex', gap: 3, flexShrink: 0 }}>
                                      <button
                                        type="button"
                                        className={`arc-btn ${occ.effectiveAction === 'italic' ? 'arc-btn-primary' : ''}`}
                                        style={{ height: 22, fontSize: 10.5, padding: '0 6px' }}
                                        onClick={() => setWorkTitleActionForKeys([occ.key], 'italic')}
                                      >
                                        {isZh ? '斜体' : 'Italic'}
                                      </button>
                                      <button
                                        type="button"
                                        className={`arc-btn ${occ.effectiveAction === 'guillemet' ? 'arc-btn-primary' : ''}`}
                                        style={{ height: 22, fontSize: 10.5, padding: '0 6px' }}
                                        onClick={() => setWorkTitleActionForKeys([occ.key], 'guillemet')}
                                      >
                                        《》
                                      </button>
                                      <button
                                        type="button"
                                        className="arc-btn"
                                        style={{ height: 22, fontSize: 10.5, padding: '0 6px' }}
                                        onClick={() => setWorkTitleActionForKeys([occ.key], 'ignore')}
                                      >
                                        {isZh ? '忽略' : 'Skip'}
                                      </button>
                                    </div>
                                  </div>
                                ))}
                              </div>
                            )}
                          </div>
                        )}
                      </div>
                    );
                  })
                )}
              </div>

              {/* Group 2: Suspected Candidates */}
              {groupedSuspectedTitles.length > 0 && (
                <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                  <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                    <strong style={{ fontSize: 12.5, color: '#d97706' }}>
                      {isZh
                        ? `疑似候选字段（${groupedSuspectedTitles.length} 项 · 默认不改动，需确认后应用）`
                        : `Suspected Candidates (${groupedSuspectedTitles.length})`}
                    </strong>
                    <button
                      type="button"
                      className="arc-btn"
                      style={{ height: 24, fontSize: 11 }}
                      onClick={includeAllSuspectedWorkTitles}
                    >
                      <Sparkles size={11} />
                      <span>{isZh ? '全部确认应用' : 'Apply All'}</span>
                    </button>
                  </div>
                  {groupedSuspectedTitles.map((grp) => {
                    const first = grp.items[0];
                    return (
                      <div
                        key={`sus_${grp.text}`}
                        style={{
                          padding: '8px 10px',
                          borderRadius: 'var(--arc-radius-sm)',
                          border: '1px solid rgba(217, 119, 6, 0.35)',
                          background: 'rgba(217, 119, 6, 0.06)',
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'space-between',
                          gap: 8,
                          fontSize: 12,
                        }}
                      >
                        <div style={{ flex: 1, minWidth: 0 }}>
                          <div style={{ display: 'flex', gap: 6, alignItems: 'center', marginBottom: 3, flexWrap: 'wrap' }}>
                            <strong>{grp.text}</strong>
                            <span className="arc-badge" style={{ fontSize: 10 }}>
                              {grp.reasons.join(' / ')}
                            </span>
                            {grp.items.length > 1 && (
                              <span className="arc-badge" style={{ fontSize: 10 }}>
                                {isZh ? `共 ${grp.items.length} 处` : `${grp.items.length}x`}
                              </span>
                            )}
                          </div>
                          <div style={{ fontSize: 11.5, color: 'var(--text-secondary)', lineHeight: 1.45 }}>
                            #{first.blockIndex + 1} · {first.excerpt}
                          </div>
                        </div>
                        <div style={{ display: 'flex', gap: 4, flexShrink: 0 }}>
                          <button
                            type="button"
                            className="arc-btn arc-btn-primary"
                            style={{ height: 24, fontSize: 11, padding: '0 8px' }}
                            onClick={() => setWorkTitleActionForKeys(grp.keys, grp.suggestedStyle)}
                          >
                            {grp.suggestedStyle === 'guillemet'
                              ? isZh
                                ? '加《书名号》'
                                : 'Use 《》'
                              : isZh
                                ? '设为斜体'
                                : 'Italicize'}
                          </button>
                          <button
                            type="button"
                            className="arc-btn"
                            style={{ height: 24, fontSize: 11, padding: '0 8px' }}
                            onClick={() =>
                              setWorkTitleActionForKeys(
                                grp.keys,
                                grp.suggestedStyle === 'guillemet' ? 'italic' : 'guillemet',
                              )
                            }
                          >
                            {grp.suggestedStyle === 'guillemet'
                              ? isZh
                                ? '改用斜体'
                                : 'Italic'
                              : isZh
                                ? '改用《》'
                                : '《》'}
                          </button>
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}

              {/* Group 3: Ignored Recommended Candidates (Collapsible) */}
              {groupedIgnoredTitles.length > 0 && (
                <div
                  style={{
                    border: '1px dashed var(--border-subtle)',
                    borderRadius: 'var(--arc-radius-sm)',
                    padding: '7px 10px',
                  }}
                >
                  <button
                    type="button"
                    onClick={() => setIgnoredTitlesOpen((v) => !v)}
                    style={{
                      width: '100%',
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      background: 'transparent',
                      border: 'none',
                      padding: 0,
                      cursor: 'pointer',
                      color: 'var(--text-muted)',
                      fontSize: 11.5,
                      fontWeight: 600,
                    }}
                  >
                    <span>
                      {isZh
                        ? `已手动忽略的自动推荐（${groupedIgnoredTitles.length} 项）`
                        : `Ignored Suggestions (${groupedIgnoredTitles.length})`}
                    </span>
                    {ignoredTitlesOpen ? <ChevronDown size={13} /> : <ChevronRight size={13} />}
                  </button>
                  {ignoredTitlesOpen && (
                    <div style={{ display: 'flex', flexDirection: 'column', gap: 4, marginTop: 6 }}>
                      {groupedIgnoredTitles.map((grp) => (
                        <div
                          key={`ign_${grp.text}`}
                          style={{
                            display: 'flex',
                            alignItems: 'center',
                            justifyContent: 'space-between',
                            gap: 8,
                            fontSize: 11.5,
                            padding: '4px 6px',
                            borderRadius: 'var(--arc-radius-sm)',
                            background: 'var(--bg-subtle)',
                          }}
                        >
                          <span style={{ flex: 1, minWidth: 0, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                            {grp.text}（{grp.items.length} 处）
                          </span>
                          <button
                            type="button"
                            className="arc-btn"
                            style={{ height: 22, fontSize: 10.5 }}
                            onClick={() => setWorkTitleActionForKeys(grp.keys, null)}
                          >
                            <RotateCcw size={11} />
                            <span>{isZh ? '恢复建议' : 'Restore'}</span>
                          </button>
                        </div>
                      ))}
                    </div>
                  )}
                </div>
              )}
            </>
          )}
        </div>

        <div className="arc-modal-footer">
          {step === 'titles' ? (
            <>
              <button
                type="button"
                className="arc-btn"
                onClick={() => setStep(needsQuoteConfirmStep ? 'quotes' : 'config')}
              >
                {isZh ? '← 返回上一步' : '← Back'}
              </button>
              <button
                type="button"
                className="arc-btn arc-btn-primary"
                disabled={exporting}
                onClick={handleSubmit}
              >
                <Download size={14} />
                <span>
                  {exporting
                    ? isZh
                      ? '正在导出...'
                      : 'Exporting...'
                    : isZh
                      ? `确认并导出 (${fullFilename})`
                      : `Confirm & Export (${fullFilename})`}
                </span>
              </button>
            </>
          ) : step === 'quotes' ? (
            <>
              <button type="button" className="arc-btn" onClick={() => setStep('config')}>
                {isZh ? '← 返回上一步' : '← Back'}
              </button>
              <button
                type="button"
                className="arc-btn arc-btn-primary"
                onClick={() => setStep('titles')}
              >
                <BookOpen size={14} />
                <span>
                  {isZh
                    ? `下一步：书名号/斜体确认 (${workTitleAnalysis.recommendedItems.length} 项)`
                    : 'Next: Titles & Italics →'}
                </span>
              </button>
            </>
          ) : (
            <>
              <button type="button" className="arc-btn" onClick={onClose}>
                {isZh ? '取消' : 'Cancel'}
              </button>
              {needsQuoteConfirmStep ? (
                <button
                  type="button"
                  className="arc-btn arc-btn-primary"
                  onClick={() => setStep('quotes')}
                >
                  <Quote size={14} />
                  <span>
                    {isZh
                      ? `下一步：长引用确认 (${longQuoteAnalysis.matchedItems.length} 命中)`
                      : 'Next: Confirm Long Quotes →'}
                  </span>
                </button>
              ) : (
                <button
                  type="button"
                  className="arc-btn arc-btn-primary"
                  onClick={() => setStep('titles')}
                >
                  <BookOpen size={14} />
                  <span>
                    {isZh
                      ? `下一步：书名号/斜体确认 (${workTitleAnalysis.recommendedItems.length} 项)`
                      : 'Next: Titles & Italics →'}
                  </span>
                </button>
              )}
            </>
          )}
        </div>
      </div>
    </div>
  );
};
