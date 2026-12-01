import JSZip from 'jszip';
import {
  DOMParser,
  XMLSerializer,
  type Element as XmlElement,
  type Node as XmlNode,
} from '@xmldom/xmldom';
import type {
  DocxBlockStyleEntry,
  DocxSectionBreakType,
  DocxStyleSidecar,
  EditorFormat,
  ExportTemplate,
  LongQuoteConfig,
  LongQuoteOverrideDecision,
  LongQuoteStyleSpec,
  TableBorderSpec,
  TableStylePreset,
  WordBorderStyle,
} from '../../types/archive';
import { INSERTION_ANCHOR_TOKEN, parseDocxBytes } from './docxParser';
import { parseStructureAnchorLine } from './documentLayoutEngine';

const W_NS = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const BUILTIN_TIMESTAMP = '2026-01-01T00:00:00.000Z';

function localName(node: XmlNode | null | undefined): string {
  if (!node) return '';
  const el = node as XmlElement;
  return el.localName || (el.nodeName ? el.nodeName.replace(/^.*:/, '') : '');
}

function getAttr(el: XmlElement | null | undefined, name: string): string {
  if (!el) return '';
  return el.getAttribute(`w:${name}`) || el.getAttribute(`r:${name}`) || el.getAttribute(name) || '';
}

function childElements(node: XmlNode): XmlElement[] {
  const out: XmlElement[] = [];
  for (let i = 0; i < node.childNodes.length; i++) {
    const ch = node.childNodes[i];
    if (ch.nodeType === 1) out.push(ch as XmlElement);
  }
  return out;
}

function escapeXml(str: string): string {
  return str
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/g, '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function normalizeColorHex(hex?: string, fallback = '000000'): string {
  if (!hex) return fallback;
  const cleaned = hex.trim().replace(/^#/, '');
  if (!cleaned) return fallback;
  if (cleaned.toLowerCase() === 'auto') return 'auto';
  return cleaned.toUpperCase();
}

function noneBorder(): TableBorderSpec {
  return { style: 'none', sizeEighthPt: 0, color: 'auto' };
}

// ============================================================================
// Built-in Table Style Presets & Long Quote Defaults
// ============================================================================

export const BUILTIN_TABLE_STYLE_PRESETS: TableStylePreset[] = [
  {
    id: 'builtin_table_three_line',
    name: '学术三线表 (Three-Line)',
    description: '标准期刊/学位论文三线表：顶底 1.5pt 粗黑线，表头下 0.75pt 细黑线，无竖线与内部横线。',
    isBuiltin: true,
    source: 'builtin',
    createdAt: BUILTIN_TIMESTAMP,
    updatedAt: BUILTIN_TIMESTAMP,
    alignment: 'center',
    widthType: 'pct',
    widthValue: 5000,
    cellMarginTopTwips: 80,
    cellMarginBottomTwips: 80,
    cellMarginLeftTwips: 120,
    cellMarginRightTwips: 120,
    cellVAlign: 'center',
    repeatHeaderRow: true,
    cantSplitRows: true,
    borderTop: { style: 'single', sizeEighthPt: 12, color: '000000' },
    borderBottom: { style: 'single', sizeEighthPt: 12, color: '000000' },
    borderLeft: noneBorder(),
    borderRight: noneBorder(),
    borderInsideH: noneBorder(),
    borderInsideV: noneBorder(),
    headerBottomBorder: { style: 'single', sizeEighthPt: 6, color: '000000' },
    bandedRows: false,
    headerFontEastAsia: '宋体',
    headerFontAscii: 'Times New Roman',
    headerFontSizeHalfPt: 21,
    headerBold: true,
    headerColorHex: '000000',
    headerAlignment: 'center',
    bodyFontEastAsia: '宋体',
    bodyFontAscii: 'Times New Roman',
    bodyFontSizeHalfPt: 21,
    bodyColorHex: '000000',
    bodyAlignment: 'center',
    lineSpacing: 240,
  },
  {
    id: 'builtin_table_standard_grid',
    name: '标准网格表 (Standard Grid)',
    description: '全框 0.5pt 实线网格，浅灰表头底纹与加粗居中标题，适合数据明细展示。',
    isBuiltin: true,
    source: 'builtin',
    createdAt: BUILTIN_TIMESTAMP,
    updatedAt: BUILTIN_TIMESTAMP,
    alignment: 'center',
    widthType: 'pct',
    widthValue: 5000,
    cellMarginTopTwips: 80,
    cellMarginBottomTwips: 80,
    cellMarginLeftTwips: 120,
    cellMarginRightTwips: 120,
    cellVAlign: 'center',
    repeatHeaderRow: true,
    cantSplitRows: true,
    borderTop: { style: 'single', sizeEighthPt: 4, color: '333333' },
    borderBottom: { style: 'single', sizeEighthPt: 4, color: '333333' },
    borderLeft: { style: 'single', sizeEighthPt: 4, color: '333333' },
    borderRight: { style: 'single', sizeEighthPt: 4, color: '333333' },
    borderInsideH: { style: 'single', sizeEighthPt: 4, color: '333333' },
    borderInsideV: { style: 'single', sizeEighthPt: 4, color: '333333' },
    headerBottomBorder: { style: 'single', sizeEighthPt: 6, color: '333333' },
    headerFillHex: 'F3F4F6',
    bandedRows: false,
    headerFontEastAsia: '黑体',
    headerFontAscii: 'Times New Roman',
    headerFontSizeHalfPt: 21,
    headerBold: true,
    headerColorHex: '111827',
    headerAlignment: 'center',
    bodyFontEastAsia: '宋体',
    bodyFontAscii: 'Times New Roman',
    bodyFontSizeHalfPt: 21,
    bodyColorHex: '1F2937',
    bodyAlignment: 'left',
    lineSpacing: 240,
  },
  {
    id: 'builtin_table_banded_modern',
    name: '现代斑马纹表 (Modern Banded)',
    description: '蓝调主题顶底线配合浅色表头底纹与隔行斑马纹，兼顾阅读对比度。',
    isBuiltin: true,
    source: 'builtin',
    createdAt: BUILTIN_TIMESTAMP,
    updatedAt: BUILTIN_TIMESTAMP,
    alignment: 'center',
    widthType: 'pct',
    widthValue: 5000,
    cellMarginTopTwips: 90,
    cellMarginBottomTwips: 90,
    cellMarginLeftTwips: 120,
    cellMarginRightTwips: 120,
    cellVAlign: 'center',
    repeatHeaderRow: true,
    cantSplitRows: true,
    borderTop: { style: 'single', sizeEighthPt: 8, color: '2563EB' },
    borderBottom: { style: 'single', sizeEighthPt: 8, color: '2563EB' },
    borderLeft: noneBorder(),
    borderRight: noneBorder(),
    borderInsideH: { style: 'single', sizeEighthPt: 4, color: 'E2E8F0' },
    borderInsideV: noneBorder(),
    headerBottomBorder: { style: 'single', sizeEighthPt: 6, color: '2563EB' },
    headerFillHex: 'EFF6FF',
    bandedRows: true,
    bandedRowFillHex: 'F8FAFC',
    headerFontEastAsia: '微软雅黑',
    headerFontAscii: 'Calibri',
    headerFontSizeHalfPt: 21,
    headerBold: true,
    headerColorHex: '1E3A8A',
    headerAlignment: 'center',
    bodyFontEastAsia: '微软雅黑',
    bodyFontAscii: 'Calibri',
    bodyFontSizeHalfPt: 20,
    bodyColorHex: '1E293B',
    bodyAlignment: 'left',
    lineSpacing: 240,
  },
  {
    id: 'builtin_table_minimal_horizontal',
    name: '极简横线表 (Minimal Horizontal)',
    description: '干净的横线分隔表，无竖线与底纹，适合清爽排版。',
    isBuiltin: true,
    source: 'builtin',
    createdAt: BUILTIN_TIMESTAMP,
    updatedAt: BUILTIN_TIMESTAMP,
    alignment: 'center',
    widthType: 'pct',
    widthValue: 5000,
    cellMarginTopTwips: 70,
    cellMarginBottomTwips: 70,
    cellMarginLeftTwips: 110,
    cellMarginRightTwips: 110,
    cellVAlign: 'center',
    repeatHeaderRow: true,
    cantSplitRows: true,
    borderTop: { style: 'single', sizeEighthPt: 8, color: '111827' },
    borderBottom: { style: 'single', sizeEighthPt: 8, color: '111827' },
    borderLeft: noneBorder(),
    borderRight: noneBorder(),
    borderInsideH: { style: 'single', sizeEighthPt: 4, color: 'D1D5DB' },
    borderInsideV: noneBorder(),
    headerBottomBorder: { style: 'single', sizeEighthPt: 6, color: '111827' },
    bandedRows: false,
    headerFontEastAsia: '宋体',
    headerFontAscii: 'Times New Roman',
    headerFontSizeHalfPt: 21,
    headerBold: true,
    headerColorHex: '111827',
    headerAlignment: 'center',
    bodyFontEastAsia: '宋体',
    bodyFontAscii: 'Times New Roman',
    bodyFontSizeHalfPt: 21,
    bodyColorHex: '111827',
    bodyAlignment: 'left',
    lineSpacing: 240,
  },
];

export function getAllTableStylePresets(customPresets: TableStylePreset[] = []): TableStylePreset[] {
  const customIds = new Set(customPresets.map((p) => p.id));
  return [
    ...customPresets,
    ...BUILTIN_TABLE_STYLE_PRESETS.filter((b) => !customIds.has(b.id)),
  ];
}

export const DEFAULT_LONG_QUOTE_CONFIG: LongQuoteConfig = {
  enabled: true,
  preferTemplateStyle: true,
  detectExplicitSyntax: true,
  detectDocxQuoteStyle: true,
  detectHeuristic: true,
  heuristicRequireQuotes: true,
  heuristicMinChars: 40,
  heuristicMinLines: 3,
  estimatedCharsPerLine: 35,
  style: {
    fontEastAsia: '楷体',
    fontAscii: 'Times New Roman',
    fontSizeHalfPt: 21,
    italic: false,
    bold: false,
    colorHex: '374151',
    alignment: 'both',
    leftIndentTwips: 720,
    rightIndentTwips: 360,
    firstLineIndentTwips: 0,
    spaceBeforeTwips: 120,
    spaceAfterTwips: 120,
    lineSpacing: 276,
    lineRule: 'auto',
    leftBorderColorHex: 'CBD5E1',
    leftBorderSizeEighthPt: 12,
  },
};

export function createBlankTablePreset(name = '自定义表格预设'): TableStylePreset {
  const now = new Date().toISOString();
  return {
    ...BUILTIN_TABLE_STYLE_PRESETS[0],
    id: `tbl_preset_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
    name,
    description: '自定义 Word 表格样式预设',
    isBuiltin: false,
    source: 'custom',
    createdAt: now,
    updatedAt: now,
  };
}

// ============================================================================
// Shared Body Block Normalization & Classification
// ============================================================================

export interface ParsedEditBlock {
  raw: string;
  trimmed: string;
  kind: DocxBlockStyleEntry['kind'];
  headingLevel?: number;
  content: string;
  tableRows?: string[][];
  sectionId?: string;
  sectionBreakType?: DocxSectionBreakType;
  tocId?: string;
  tocMinLevel?: number;
  tocMaxLevel?: number;
  isQuote?: boolean;
}

export function normalizeBodyLines(bodyText: string): string[] {
  const cleaned = bodyText.replaceAll(INSERTION_ANCHOR_TOKEN, '');
  const lines = cleaned.split('\n');
  const blocks: string[] = [];
  let buf: string[] = [];
  let activeEnv: 'table' | 'tabular' | 'quote' | null = null;

  const flushBuf = () => {
    if (buf.length > 0) {
      blocks.push(buf.join('\n'));
      buf = [];
    }
  };

  for (const line of lines) {
    const t = line.trim();
    if (activeEnv) {
      buf.push(line);
      if (new RegExp(`\\\\end\\{${activeEnv}\\}`).test(t)) {
        activeEnv = null;
        flushBuf();
      }
      continue;
    }

    const isBreakDirective = Boolean(parseStructureAnchorLine(t));
    if (isBreakDirective) {
      flushBuf();
      blocks.push(t);
      continue;
    }

    const envOpen = t.match(/^\\begin\{(table|tabular|quote)\}/);
    if (envOpen) {
      const envName = envOpen[1] as 'table' | 'tabular' | 'quote';
      if (new RegExp(`\\\\end\\{${envName}\\}`).test(t)) {
        flushBuf();
        blocks.push(line);
      } else {
        flushBuf();
        buf.push(line);
        activeEnv = envName;
      }
      continue;
    }

    if (t === '') {
      flushBuf();
    } else {
      buf.push(line);
    }
  }
  flushBuf();
  return blocks;
}

export function parseTableRowsFromMarkdown(trimmed: string): string[][] {
  return trimmed
    .split('\n')
    .map((r) => r.trim())
    .filter((r) => r.startsWith('|'))
    .map((r) =>
      r
        .slice(1, r.endsWith('|') ? -1 : undefined)
        .split('|')
        .map((c) => c.trim()),
    )
    .filter((cells) => !cells.every((c) => /^:?-+:?$/.test(c)));
}

export function parseTableRowsFromLatex(trimmed: string): string[][] {
  const tabM = trimmed.match(/\\begin\{tabular\}(?:\{[^}]*\})?([\s\S]*?)\\end\{tabular\}/);
  const inner = tabM ? tabM[1] : trimmed;
  const rows: string[][] = [];
  for (const rawLine of inner.split('\n')) {
    const line = rawLine.trim();
    if (!line) continue;
    if (/^\\(?:hline|toprule|midrule|bottomrule|centering|caption|label)\b/.test(line)) {
      continue;
    }
    const cleanLine = line.replace(/\s*\\\\(?:\[[^\]]*\])?\s*$/, '').trim();
    if (!cleanLine) continue;
    if (cleanLine.includes('&')) {
      rows.push(cleanLine.split('&').map((c) => c.trim()));
    } else if (!cleanLine.startsWith('\\')) {
      rows.push([cleanLine]);
    }
  }
  return rows;
}

export function classifyEditedBlock(block: string, format: EditorFormat): ParsedEditBlock | null {
  const trimmed = block.trim();
  if (!trimmed) return null;
  if (/^\[\^fn\d+\]:/.test(trimmed) || /^%\s*\[Footnote/.test(trimmed)) {
    return null;
  }
  const anchorParsed = parseStructureAnchorLine(trimmed);
  if (anchorParsed?.kind === 'page-break') {
    return {
      raw: block,
      trimmed,
      kind: 'page-break',
      content: '',
    };
  }
  if (anchorParsed?.kind === 'section-break') {
    return {
      raw: block,
      trimmed,
      kind: 'section-break',
      content: '',
      sectionId: anchorParsed.id,
      sectionBreakType: anchorParsed.breakType ?? 'nextPage',
    };
  }
  if (anchorParsed?.kind === 'toc') {
    return {
      raw: block,
      trimmed,
      kind: 'toc',
      content: '',
      tocId: anchorParsed.id || 'toc-1',
      tocMinLevel: anchorParsed.minLevel,
      tocMaxLevel: anchorParsed.maxLevel,
    };
  }
  if (trimmed.startsWith('$$') && trimmed.endsWith('$$')) {
    return {
      raw: block,
      trimmed,
      kind: 'math-block',
      content: trimmed.slice(2, -2).trim(),
    };
  }
  if (format === 'markdown' && trimmed.startsWith('|')) {
    const rows = parseTableRowsFromMarkdown(trimmed);
    if (rows.length > 0) {
      return {
        raw: block,
        trimmed,
        kind: 'table',
        content: trimmed,
        tableRows: rows,
      };
    }
  }
  if (format === 'latex' && /\\begin\{tabular\}/.test(trimmed)) {
    const rows = parseTableRowsFromLatex(trimmed);
    if (rows.length > 0) {
      return {
        raw: block,
        trimmed,
        kind: 'table',
        content: trimmed,
        tableRows: rows,
      };
    }
  }

  if (format === 'markdown') {
    const hm = trimmed.match(/^(#{1,6})\s+(.+)$/s);
    if (hm) {
      return {
        raw: block,
        trimmed,
        kind: 'heading',
        headingLevel: hm[1].length,
        content: hm[2],
      };
    }
    const mdLines = trimmed.split('\n');
    if (mdLines.length > 0 && mdLines.every((l) => /^\s*>/.test(l))) {
      const quoteContent = mdLines
        .map((l) => l.replace(/^\s*>\s?/, ''))
        .join('\n')
        .trim();
      return {
        raw: block,
        trimmed,
        kind: 'paragraph',
        content: quoteContent,
        isQuote: true,
      };
    }
  } else {
    const lm = trimmed.match(/^\\(section|subsection|subsubsection)\{(.+)\}$/s);
    if (lm) {
      const lvl = lm[1] === 'section' ? 1 : lm[1] === 'subsection' ? 2 : 3;
      return {
        raw: block,
        trimmed,
        kind: 'heading',
        headingLevel: lvl,
        content: lm[2],
      };
    }
    const qm = trimmed.match(/^\\begin\{quote\}([\s\S]*?)\\end\{quote\}$/);
    if (qm) {
      return {
        raw: block,
        trimmed,
        kind: 'paragraph',
        content: qm[1].trim(),
        isQuote: true,
      };
    }
  }

  return {
    raw: block,
    trimmed,
    kind: 'paragraph',
    content: trimmed,
  };
}

// ============================================================================
// Document Table Scanner
// ============================================================================

export interface DocumentTableSummary {
  tableIndex: number;
  key: string;
  rowCount: number;
  colCount: number;
  headerPreview: string;
  rows: string[][];
}

export function extractDocumentTables(
  bodyText: string,
  format: EditorFormat,
): DocumentTableSummary[] {
  const out: DocumentTableSummary[] = [];
  let idx = 0;
  for (const raw of normalizeBodyLines(bodyText)) {
    const blk = classifyEditedBlock(raw, format);
    if (blk?.kind === 'table' && blk.tableRows && blk.tableRows.length > 0) {
      const colCount = Math.max(1, ...blk.tableRows.map((r) => r.length));
      out.push({
        tableIndex: idx,
        key: `tbl-${idx}`,
        rowCount: blk.tableRows.length,
        colCount,
        headerPreview: blk.tableRows[0].join(' | ').slice(0, 80),
        rows: blk.tableRows,
      });
      idx++;
    }
  }
  return out;
}

// ============================================================================
// .docx Table Style Extraction (<w:style w:type="table"> & Direct <w:tbl>)
// ============================================================================

function normalizeBorderStyle(val?: string): WordBorderStyle {
  const lower = (val ?? '').toLowerCase();
  if (lower === 'none' || lower === 'nil') return 'none';
  if (lower === 'double') return 'double';
  if (lower === 'dashed' || lower === 'dashsmallgap') return 'dashed';
  if (lower === 'dotted') return 'dotted';
  if (lower === 'thick') return 'thick';
  return 'single';
}

function parseBorderElement(el: XmlElement | undefined): TableBorderSpec | undefined {
  if (!el) return undefined;
  const style = normalizeBorderStyle(getAttr(el, 'val'));
  const sz = Number(getAttr(el, 'sz'));
  const color = normalizeColorHex(getAttr(el, 'color'), style === 'none' ? 'auto' : '000000');
  return {
    style,
    sizeEighthPt: style === 'none' ? 0 : Number.isFinite(sz) && sz > 0 ? sz : 4,
    color,
  };
}

function parseTblBordersElement(
  bordersEl: XmlElement | undefined,
  target: Partial<TableStylePreset>,
): void {
  if (!bordersEl) return;
  for (const ch of childElements(bordersEl)) {
    const ln = localName(ch);
    const spec = parseBorderElement(ch);
    if (!spec) continue;
    if (ln === 'top') target.borderTop = spec;
    else if (ln === 'bottom') target.borderBottom = spec;
    else if (ln === 'left' || ln === 'start') target.borderLeft = spec;
    else if (ln === 'right' || ln === 'end') target.borderRight = spec;
    else if (ln === 'insideH') target.borderInsideH = spec;
    else if (ln === 'insideV') target.borderInsideV = spec;
  }
}

function parseTblCellMarElement(
  marEl: XmlElement | undefined,
  target: Partial<TableStylePreset>,
): void {
  if (!marEl) return;
  for (const ch of childElements(marEl)) {
    const ln = localName(ch);
    const w = Number(getAttr(ch, 'w'));
    if (!Number.isFinite(w)) continue;
    if (ln === 'top') target.cellMarginTopTwips = w;
    else if (ln === 'bottom') target.cellMarginBottomTwips = w;
    else if (ln === 'left' || ln === 'start') target.cellMarginLeftTwips = w;
    else if (ln === 'right' || ln === 'end') target.cellMarginRightTwips = w;
  }
}

function parseShdFill(tcPrEl: XmlElement | undefined): string | undefined {
  if (!tcPrEl) return undefined;
  const shd = childElements(tcPrEl).find((c) => localName(c) === 'shd');
  if (!shd) return undefined;
  const fill = getAttr(shd, 'fill');
  if (!fill || fill.toLowerCase() === 'auto') return undefined;
  return normalizeColorHex(fill, '');
}

function parseRPrTypography(
  rPrEl: XmlElement | undefined,
): {
  fontEastAsia?: string;
  fontAscii?: string;
  fontSizeHalfPt?: number;
  bold?: boolean;
  colorHex?: string;
} {
  const out: {
    fontEastAsia?: string;
    fontAscii?: string;
    fontSizeHalfPt?: number;
    bold?: boolean;
    colorHex?: string;
  } = {};
  if (!rPrEl) return out;
  for (const ch of childElements(rPrEl)) {
    const ln = localName(ch);
    if (ln === 'rFonts') {
      const ea = getAttr(ch, 'eastAsia');
      const ascii = getAttr(ch, 'ascii');
      if (ea) out.fontEastAsia = ea;
      if (ascii) out.fontAscii = ascii;
    } else if (ln === 'sz') {
      const sz = Number(getAttr(ch, 'val'));
      if (Number.isFinite(sz) && sz > 0) out.fontSizeHalfPt = sz;
    } else if (ln === 'b') {
      const val = getAttr(ch, 'val').toLowerCase();
      out.bold = val !== '0' && val !== 'false';
    } else if (ln === 'color') {
      const c = getAttr(ch, 'val');
      if (c && c.toLowerCase() !== 'auto') out.colorHex = normalizeColorHex(c);
    }
  }
  return out;
}

function parsePPrAlignment(
  pPrEl: XmlElement | undefined,
): 'left' | 'center' | 'right' | 'both' | undefined {
  if (!pPrEl) return undefined;
  const jc = childElements(pPrEl).find((c) => localName(c) === 'jc');
  const val = getAttr(jc, 'val');
  if (val === 'start') return 'left';
  if (val === 'end') return 'right';
  if (val === 'left' || val === 'center' || val === 'right' || val === 'both') return val;
  return undefined;
}

function parseTableStyleElement(
  styleEl: XmlElement,
  serializer: XMLSerializer,
  sourceFileName?: string,
): TableStylePreset | null {
  const styleId = getAttr(styleEl, 'styleId');
  if (!styleId) return null;
  const children = childElements(styleEl);
  const nameEl = children.find((c) => localName(c) === 'name');
  const styleName = getAttr(nameEl, 'val') || styleId;

  const tblPr = children.find((c) => localName(c) === 'tblPr');
  const tcPr = children.find((c) => localName(c) === 'tcPr');
  const pPr = children.find((c) => localName(c) === 'pPr');
  const rPr = children.find((c) => localName(c) === 'rPr');
  const tblStylePrs = children.filter((c) => localName(c) === 'tblStylePr');

  const isTableNormal =
    styleId.toLowerCase() === 'tablenormal' || styleName.toLowerCase() === 'normal table';
  const hasBordersOrShading =
    Boolean(tblPr && childElements(tblPr).some((c) => localName(c) === 'tblBorders')) ||
    Boolean(parseShdFill(tcPr)) ||
    tblStylePrs.length > 0;
  if (isTableNormal && !hasBordersOrShading) {
    return null;
  }

  const now = new Date().toISOString();
  const base = createBlankTablePreset(styleName);
  const patch: Partial<TableStylePreset> = {
    id: `tbl_docx_${styleId}_${Date.now().toString(36)}`,
    name: styleName,
    description: sourceFileName ? `提取自 ${sourceFileName} (${styleId})` : `Word 表格样式 (${styleId})`,
    source: 'docx-extracted',
    sourceFileName,
    createdAt: now,
    updatedAt: now,
    extractedStyleId: styleId,
    rawTableStyleXml: serializer.serializeToString(styleEl),
    rawTblPrXml: tblPr ? serializer.serializeToString(tblPr) : undefined,
  };

  if (tblPr) {
    for (const ch of childElements(tblPr)) {
      const ln = localName(ch);
      if (ln === 'jc') {
        const v = getAttr(ch, 'val');
        if (v === 'left' || v === 'center' || v === 'right') patch.alignment = v;
        else if (v === 'start') patch.alignment = 'left';
        else if (v === 'end') patch.alignment = 'right';
      } else if (ln === 'tblW') {
        const wt = getAttr(ch, 'type');
        const w = Number(getAttr(ch, 'w'));
        if (wt === 'pct' || wt === 'dxa' || wt === 'auto') patch.widthType = wt;
        if (Number.isFinite(w) && w >= 0) patch.widthValue = w;
      } else if (ln === 'tblBorders') {
        parseTblBordersElement(ch, patch);
      } else if (ln === 'tblCellMar') {
        parseTblCellMarElement(ch, patch);
      }
    }
  }

  if (tcPr) {
    const vAlign = childElements(tcPr).find((c) => localName(c) === 'vAlign');
    const va = getAttr(vAlign, 'val');
    if (va === 'top' || va === 'center' || va === 'bottom') patch.cellVAlign = va;
    const fill = parseShdFill(tcPr);
    if (fill) patch.headerFillHex = fill;
  }

  if (pPr) {
    const align = parsePPrAlignment(pPr);
    if (align) {
      patch.bodyAlignment = align;
      patch.headerAlignment = align;
    }
    const sp = childElements(pPr).find((c) => localName(c) === 'spacing');
    const line = Number(getAttr(sp, 'line'));
    if (Number.isFinite(line) && line > 0) patch.lineSpacing = line;
  }

  const bodyTypo = parseRPrTypography(rPr);
  if (bodyTypo.fontEastAsia) patch.bodyFontEastAsia = bodyTypo.fontEastAsia;
  if (bodyTypo.fontAscii) patch.bodyFontAscii = bodyTypo.fontAscii;
  if (bodyTypo.fontSizeHalfPt) patch.bodyFontSizeHalfPt = bodyTypo.fontSizeHalfPt;
  if (bodyTypo.colorHex) patch.bodyColorHex = bodyTypo.colorHex;

  for (const tsp of tblStylePrs) {
    const type = getAttr(tsp, 'type');
    const subTcPr = childElements(tsp).find((c) => localName(c) === 'tcPr');
    const subPPr = childElements(tsp).find((c) => localName(c) === 'pPr');
    const subRPr = childElements(tsp).find((c) => localName(c) === 'rPr');
    if (type === 'firstRow') {
      const hFill = parseShdFill(subTcPr);
      if (hFill) patch.headerFillHex = hFill;
      const tcBorders = subTcPr
        ? childElements(subTcPr).find((c) => localName(c) === 'tcBorders')
        : undefined;
      const bottomBdr = tcBorders
        ? childElements(tcBorders).find((c) => localName(c) === 'bottom')
        : undefined;
      const parsedBottom = parseBorderElement(bottomBdr);
      if (parsedBottom && parsedBottom.style !== 'none') {
        patch.headerBottomBorder = parsedBottom;
      }
      const hAlign = parsePPrAlignment(subPPr);
      if (hAlign) patch.headerAlignment = hAlign;
      const hTypo = parseRPrTypography(subRPr);
      if (hTypo.fontEastAsia) patch.headerFontEastAsia = hTypo.fontEastAsia;
      if (hTypo.fontAscii) patch.headerFontAscii = hTypo.fontAscii;
      if (hTypo.fontSizeHalfPt) patch.headerFontSizeHalfPt = hTypo.fontSizeHalfPt;
      if (hTypo.bold !== undefined) patch.headerBold = hTypo.bold;
      if (hTypo.colorHex) patch.headerColorHex = hTypo.colorHex;
    } else if (type === 'band1Horz') {
      const bandFill = parseShdFill(subTcPr);
      if (bandFill) {
        patch.bandedRows = true;
        patch.bandedRowFillHex = bandFill;
      }
    }
  }

  return { ...base, ...patch };
}

export function extractTablePresetFromSampleXml(
  rawTableXml: string,
  name = '提取的表格样式',
  sourceFileName?: string,
): TableStylePreset | null {
  if (!rawTableXml || !rawTableXml.trim()) return null;
  try {
    const parser = new DOMParser();
    const serializer = new XMLSerializer();
    const wrapped = rawTableXml.includes('xmlns:w=')
      ? rawTableXml
      : `<w:document xmlns:w="${W_NS}">${rawTableXml}</w:document>`;
    const dom = parser.parseFromString(wrapped, 'application/xml');
    const tblEl =
      localName(dom.documentElement) === 'tbl'
        ? dom.documentElement
        : dom.documentElement
          ? childElements(dom.documentElement).find((c) => localName(c) === 'tbl')
          : undefined;
    if (!tblEl) return null;

    const tblPr = childElements(tblEl).find((c) => localName(c) === 'tblPr');
    const trs = childElements(tblEl).filter((c) => localName(c) === 'tr');
    const now = new Date().toISOString();
    const base = createBlankTablePreset(name);
    const patch: Partial<TableStylePreset> = {
      id: `tbl_sample_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 5)}`,
      name,
      description: sourceFileName ? `从 ${sourceFileName} 表格范例提取` : '从文档表格范例提取',
      source: 'docx-extracted',
      sourceFileName,
      createdAt: now,
      updatedAt: now,
      rawTblPrXml: tblPr ? serializer.serializeToString(tblPr) : undefined,
    };

    if (tblPr) {
      for (const ch of childElements(tblPr)) {
        const ln = localName(ch);
        if (ln === 'tblStyle') {
          const sid = getAttr(ch, 'val');
          if (sid) patch.extractedStyleId = sid;
        } else if (ln === 'jc') {
          const v = getAttr(ch, 'val');
          if (v === 'left' || v === 'center' || v === 'right') patch.alignment = v;
        } else if (ln === 'tblW') {
          const wt = getAttr(ch, 'type');
          const w = Number(getAttr(ch, 'w'));
          if (wt === 'pct' || wt === 'dxa' || wt === 'auto') patch.widthType = wt;
          if (Number.isFinite(w) && w >= 0) patch.widthValue = w;
        } else if (ln === 'tblBorders') {
          parseTblBordersElement(ch, patch);
        } else if (ln === 'tblCellMar') {
          parseTblCellMarElement(ch, patch);
        }
      }
    }

    if (trs.length > 0) {
      const trPr0 = childElements(trs[0]).find((c) => localName(c) === 'trPr');
      if (trPr0) {
        patch.repeatHeaderRow = childElements(trPr0).some((c) => localName(c) === 'tblHeader');
        patch.cantSplitRows = childElements(trPr0).some((c) => localName(c) === 'cantSplit');
      }
      const firstTc = childElements(trs[0]).find((c) => localName(c) === 'tc');
      const firstTcPr = firstTc
        ? childElements(firstTc).find((c) => localName(c) === 'tcPr')
        : undefined;
      if (firstTcPr) {
        const fill = parseShdFill(firstTcPr);
        if (fill) patch.headerFillHex = fill;
        const va = getAttr(
          childElements(firstTcPr).find((c) => localName(c) === 'vAlign'),
          'val',
        );
        if (va === 'top' || va === 'center' || va === 'bottom') patch.cellVAlign = va;
        const tcBorders = childElements(firstTcPr).find((c) => localName(c) === 'tcBorders');
        const bottomEl = tcBorders
          ? childElements(tcBorders).find((c) => localName(c) === 'bottom')
          : undefined;
        const hb = parseBorderElement(bottomEl);
        if (hb && hb.style !== 'none') patch.headerBottomBorder = hb;
      }
      const firstP = firstTc ? childElements(firstTc).find((c) => localName(c) === 'p') : undefined;
      const firstPPr = firstP ? childElements(firstP).find((c) => localName(c) === 'pPr') : undefined;
      const hAlign = parsePPrAlignment(firstPPr);
      if (hAlign) patch.headerAlignment = hAlign;
      const firstR = firstP ? childElements(firstP).find((c) => localName(c) === 'r') : undefined;
      const firstRPr = firstR ? childElements(firstR).find((c) => localName(c) === 'rPr') : undefined;
      const hTypo = parseRPrTypography(firstRPr);
      if (hTypo.fontEastAsia) patch.headerFontEastAsia = hTypo.fontEastAsia;
      if (hTypo.fontAscii) patch.headerFontAscii = hTypo.fontAscii;
      if (hTypo.fontSizeHalfPt) patch.headerFontSizeHalfPt = hTypo.fontSizeHalfPt;
      if (hTypo.bold !== undefined) patch.headerBold = hTypo.bold;
      if (hTypo.colorHex) patch.headerColorHex = hTypo.colorHex;
    }

    if (trs.length > 1) {
      const bodyTc = childElements(trs[1]).find((c) => localName(c) === 'tc');
      const bodyTcPr = bodyTc ? childElements(bodyTc).find((c) => localName(c) === 'tcPr') : undefined;
      const bodyFill = parseShdFill(bodyTcPr);
      if (bodyFill) {
        patch.bandedRows = true;
        patch.bandedRowFillHex = bodyFill;
      }
      const bodyP = bodyTc ? childElements(bodyTc).find((c) => localName(c) === 'p') : undefined;
      const bodyPPr = bodyP ? childElements(bodyP).find((c) => localName(c) === 'pPr') : undefined;
      const bAlign = parsePPrAlignment(bodyPPr);
      if (bAlign) patch.bodyAlignment = bAlign;
      const bodyR = bodyP ? childElements(bodyP).find((c) => localName(c) === 'r') : undefined;
      const bodyRPr = bodyR ? childElements(bodyR).find((c) => localName(c) === 'rPr') : undefined;
      const bTypo = parseRPrTypography(bodyRPr);
      if (bTypo.fontEastAsia) patch.bodyFontEastAsia = bTypo.fontEastAsia;
      if (bTypo.fontAscii) patch.bodyFontAscii = bTypo.fontAscii;
      if (bTypo.fontSizeHalfPt) patch.bodyFontSizeHalfPt = bTypo.fontSizeHalfPt;
      if (bTypo.colorHex) patch.bodyColorHex = bTypo.colorHex;
    }

    return { ...base, ...patch };
  } catch {
    return null;
  }
}

export async function extractTablePresetsFromDocx(
  bytes: Uint8Array,
  sourceFileName = 'document.docx',
): Promise<TableStylePreset[]> {
  const zip = await JSZip.loadAsync(bytes);
  const parser = new DOMParser();
  const serializer = new XMLSerializer();
  const out: TableStylePreset[] = [];
  const seenIds = new Set<string>();

  const stylesXml = await zip.file('word/styles.xml')?.async('string');
  if (stylesXml) {
    const sDom = parser.parseFromString(stylesXml, 'application/xml');
    const nodes = sDom.getElementsByTagName('*');
    for (let i = 0; i < nodes.length; i++) {
      const el = nodes[i];
      if (localName(el) !== 'style') continue;
      if (getAttr(el, 'type') !== 'table') continue;
      const preset = parseTableStyleElement(el, serializer, sourceFileName);
      if (preset) {
        out.push(preset);
        if (preset.extractedStyleId) seenIds.add(preset.extractedStyleId);
      }
    }
  }

  const docXml = await zip.file('word/document.xml')?.async('string');
  if (docXml) {
    const dDom = parser.parseFromString(docXml, 'application/xml');
    const tbls = dDom.getElementsByTagName('*');
    let sampleSeq = 1;
    for (let i = 0; i < tbls.length; i++) {
      const el = tbls[i];
      if (localName(el) !== 'tbl') continue;
      const rawXml = serializer.serializeToString(el);
      const hasDirectFormatting =
        /<(?:w:)?tblBorders\b/.test(rawXml) ||
        /<(?:w:)?tcBorders\b/.test(rawXml) ||
        /<(?:w:)?shd\b/.test(rawXml);
      if (out.length === 0 || hasDirectFormatting) {
        const extracted = extractTablePresetFromSampleXml(
          rawXml,
          `${sourceFileName.replace(/\.docx?$/i, '')} 表格#${sampleSeq}`,
          sourceFileName,
        );
        if (extracted) {
          if (extracted.extractedStyleId && seenIds.has(extracted.extractedStyleId) && !hasDirectFormatting) {
            continue;
          }
          out.push(extracted);
          sampleSeq++;
        }
      }
    }
  }

  return out;
}

// ============================================================================
// OOXML Table Rendering (Strict ECMA-376 Child Order)
// ============================================================================

function borderTagXml(tagName: string, spec: TableBorderSpec): string {
  if (spec.style === 'none' || spec.sizeEighthPt <= 0) {
    return `<w:${tagName} w:val="none" w:sz="0" w:space="0" w:color="auto"/>`;
  }
  const color = normalizeColorHex(spec.color, '000000');
  return `<w:${tagName} w:val="${escapeXml(spec.style)}" w:sz="${Math.max(2, Math.round(spec.sizeEighthPt))}" w:space="0" w:color="${escapeXml(color)}"/>`;
}

function buildPresetCellRPrXml(preset: TableStylePreset, isHeader: boolean): string | undefined {
  const ea = isHeader ? preset.headerFontEastAsia : preset.bodyFontEastAsia;
  const ascii = isHeader ? preset.headerFontAscii : preset.bodyFontAscii;
  const sz = isHeader ? preset.headerFontSizeHalfPt : preset.bodyFontSizeHalfPt;
  const bold = isHeader ? preset.headerBold : false;
  const color = isHeader ? preset.headerColorHex : preset.bodyColorHex;

  const parts: string[] = [];
  if (ea || ascii) {
    const attrs: string[] = [];
    if (ascii) attrs.push(`w:ascii="${escapeXml(ascii)}"`);
    if (ea) attrs.push(`w:eastAsia="${escapeXml(ea)}"`);
    if (ascii) attrs.push(`w:hAnsi="${escapeXml(ascii)}"`);
    parts.push(`<w:rFonts ${attrs.join(' ')}/>`);
  }
  if (bold) parts.push('<w:b/>');
  if (color && color.toLowerCase() !== 'auto') {
    parts.push(`<w:color w:val="${escapeXml(normalizeColorHex(color))}"/>`);
  }
  if (sz && sz > 0) {
    parts.push(`<w:sz w:val="${Math.round(sz)}"/>`);
    parts.push(`<w:szCs w:val="${Math.round(sz)}"/>`);
  }
  return parts.length > 0 ? `<w:rPr>${parts.join('')}</w:rPr>` : undefined;
}

export function buildStyledTableXml(params: {
  rows: string[][];
  preset: TableStylePreset;
  renderCellInline: (text: string, defaultRPrXml?: string) => string;
}): string {
  const { rows, preset, renderCellInline } = params;
  const colCount = Math.max(1, ...rows.map((r) => r.length));
  const totalWidth = preset.widthType === 'dxa' ? Math.max(2400, preset.widthValue) : 9000;
  const colW = Math.max(600, Math.floor(totalWidth / colCount));

  const tblPrParts: string[] = [];
  if (preset.extractedStyleId) {
    tblPrParts.push(`<w:tblStyle w:val="${escapeXml(preset.extractedStyleId)}"/>`);
  }
  tblPrParts.push(
    `<w:tblW w:w="${Math.max(0, Math.round(preset.widthValue))}" w:type="${escapeXml(preset.widthType)}"/>`,
  );
  tblPrParts.push(`<w:jc w:val="${escapeXml(preset.alignment)}"/>`);
  tblPrParts.push(
    `<w:tblBorders>${[
      borderTagXml('top', preset.borderTop),
      borderTagXml('left', preset.borderLeft),
      borderTagXml('bottom', preset.borderBottom),
      borderTagXml('right', preset.borderRight),
      borderTagXml('insideH', preset.borderInsideH),
      borderTagXml('insideV', preset.borderInsideV),
    ].join('')}</w:tblBorders>`,
  );
  tblPrParts.push(
    `<w:tblCellMar><w:top w:w="${Math.max(0, Math.round(preset.cellMarginTopTwips))}" w:type="dxa"/><w:left w:w="${Math.max(0, Math.round(preset.cellMarginLeftTwips))}" w:type="dxa"/><w:bottom w:w="${Math.max(0, Math.round(preset.cellMarginBottomTwips))}" w:type="dxa"/><w:right w:w="${Math.max(0, Math.round(preset.cellMarginRightTwips))}" w:type="dxa"/></w:tblCellMar>`,
  );
  tblPrParts.push(
    `<w:tblLook w:val="04A0" w:firstRow="1" w:lastRow="0" w:firstColumn="0" w:lastColumn="0" w:noHBand="${preset.bandedRows ? '0' : '1'}" w:noVBand="1"/>`,
  );

  const tblGrid = `<w:tblGrid>${`<w:gridCol w:w="${colW}"/>`.repeat(colCount)}</w:tblGrid>`;
  const headerRPr = buildPresetCellRPrXml(preset, true);
  const bodyRPr = buildPresetCellRPrXml(preset, false);

  const trsXml = rows
    .map((row, rIdx) => {
      const isHeader = rIdx === 0;
      const trPrParts: string[] = [];
      if (preset.cantSplitRows) trPrParts.push('<w:cantSplit/>');
      if (isHeader && preset.repeatHeaderRow) trPrParts.push('<w:tblHeader/>');
      const trPrXml = trPrParts.length > 0 ? `<w:trPr>${trPrParts.join('')}</w:trPr>` : '';

      const rowAlign = isHeader ? preset.headerAlignment : preset.bodyAlignment;
      const pPrParts: string[] = [];
      if (preset.lineSpacing && preset.lineSpacing > 0) {
        pPrParts.push(`<w:spacing w:before="0" w:after="0" w:line="${Math.round(preset.lineSpacing)}" w:lineRule="auto"/>`);
      } else {
        pPrParts.push('<w:spacing w:before="0" w:after="0"/>');
      }
      if (rowAlign) {
        pPrParts.push(`<w:jc w:val="${escapeXml(rowAlign)}"/>`);
      }
      const cellPPrXml = `<w:pPr>${pPrParts.join('')}</w:pPr>`;

      const rowFill = isHeader
        ? preset.headerFillHex
        : preset.bandedRows && rIdx % 2 === 1
          ? preset.bandedRowFillHex
          : undefined;

      const tcsXml = Array.from({ length: colCount }, (_, cIdx) => {
        const cellText = row[cIdx] ?? '';
        const tcPrParts: string[] = [];
        tcPrParts.push(`<w:tcW w:w="${colW}" w:type="dxa"/>`);
        if (isHeader && preset.headerBottomBorder && preset.headerBottomBorder.style !== 'none') {
          tcPrParts.push(
            `<w:tcBorders>${borderTagXml('bottom', preset.headerBottomBorder)}</w:tcBorders>`,
          );
        }
        if (rowFill && rowFill.toLowerCase() !== 'auto') {
          tcPrParts.push(
            `<w:shd w:val="clear" w:color="auto" w:fill="${escapeXml(normalizeColorHex(rowFill))}"/>`,
          );
        }
        tcPrParts.push(`<w:vAlign w:val="${escapeXml(preset.cellVAlign)}"/>`);
        const tcPrXml = `<w:tcPr>${tcPrParts.join('')}</w:tcPr>`;
        const runsXml = renderCellInline(cellText, isHeader ? headerRPr : bodyRPr);
        return `<w:tc>${tcPrXml}<w:p>${cellPPrXml}${runsXml}</w:p></w:tc>`;
      }).join('');

      return `<w:tr>${trPrXml}${tcsXml}</w:tr>`;
    })
    .join('');

  return `<w:tbl><w:tblPr>${tblPrParts.join('')}</w:tblPr>${tblGrid}${trsXml}</w:tbl>`;
}

export async function upsertTableStyleInZip(
  zip: JSZip,
  preset: TableStylePreset,
): Promise<void> {
  if (!preset.rawTableStyleXml || !preset.extractedStyleId) return;
  const existingStyles =
    (await zip.file('word/styles.xml')?.async('string')) ??
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="${W_NS}">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
</w:styles>`;

  const parser = new DOMParser();
  const serializer = new XMLSerializer();
  const dom = parser.parseFromString(existingStyles, 'application/xml');
  const root = dom.documentElement;
  if (!root) return;

  for (const ch of childElements(root)) {
    if (localName(ch) === 'style' && getAttr(ch, 'styleId') === preset.extractedStyleId) {
      root.removeChild(ch);
    }
  }

  const wrapped = preset.rawTableStyleXml.includes('xmlns:w=')
    ? preset.rawTableStyleXml
    : preset.rawTableStyleXml.replace(/^<w:style\b/, `<w:style xmlns:w="${W_NS}"`);
  const styleDoc = parser.parseFromString(wrapped, 'application/xml');
  if (styleDoc.documentElement) {
    const imported = dom.importNode
      ? dom.importNode(styleDoc.documentElement, true)
      : styleDoc.documentElement;
    root.appendChild(imported);
    zip.file('word/styles.xml', serializer.serializeToString(dom), { createFolders: false });
  }
}

// ============================================================================
// Long Quote Style Synthesis, Extraction & 3-Layer Analysis
// ============================================================================

export function computeLongQuoteParagraphKey(plainText: string, occurrenceIndex = 0): string {
  const normalized = plainText.replace(/\s+/g, ' ').trim();
  let hash = 0x811c9dc5;
  for (let i = 0; i < normalized.length; i++) {
    hash ^= normalized.charCodeAt(i);
    hash = Math.imul(hash, 0x01000193) >>> 0;
  }
  return `lq_${hash.toString(16).padStart(8, '0')}_${occurrenceIndex}`;
}

export function synthesizeLongQuotePPrXml(
  style: LongQuoteStyleSpec,
  styleId = 'ArcLongQuote',
): string {
  const parts: string[] = [];
  if (styleId) {
    parts.push(`<w:pStyle w:val="${escapeXml(styleId)}"/>`);
  }
  if (style.leftBorderColorHex && (style.leftBorderSizeEighthPt ?? 0) > 0) {
    const bColor = normalizeColorHex(style.leftBorderColorHex, 'CBD5E1');
    const bSz = Math.max(2, Math.round(style.leftBorderSizeEighthPt ?? 12));
    parts.push(
      `<w:pBdr><w:left w:val="single" w:sz="${bSz}" w:space="8" w:color="${escapeXml(bColor)}"/></w:pBdr>`,
    );
  }
  if (style.shadingFillHex && style.shadingFillHex.toLowerCase() !== 'auto') {
    parts.push(
      `<w:shd w:val="clear" w:color="auto" w:fill="${escapeXml(normalizeColorHex(style.shadingFillHex))}"/>`,
    );
  }
  if (
    style.spaceBeforeTwips !== undefined ||
    style.spaceAfterTwips !== undefined ||
    style.lineSpacing !== undefined ||
    style.lineRule !== undefined
  ) {
    const attrs: string[] = [];
    if (style.spaceBeforeTwips !== undefined) {
      attrs.push(`w:before="${Math.round(style.spaceBeforeTwips)}"`);
    }
    if (style.spaceAfterTwips !== undefined) {
      attrs.push(`w:after="${Math.round(style.spaceAfterTwips)}"`);
    }
    if (style.lineSpacing !== undefined) {
      attrs.push(`w:line="${Math.round(style.lineSpacing)}"`);
    }
    if (style.lineRule) {
      attrs.push(`w:lineRule="${escapeXml(style.lineRule)}"`);
    }
    parts.push(`<w:spacing ${attrs.join(' ')}/>`);
  }
  if (
    style.leftIndentTwips !== undefined ||
    style.rightIndentTwips !== undefined ||
    style.firstLineIndentTwips !== undefined
  ) {
    const attrs: string[] = [];
    if (style.leftIndentTwips !== undefined) {
      attrs.push(`w:left="${Math.round(style.leftIndentTwips)}"`);
    }
    if (style.rightIndentTwips !== undefined) {
      attrs.push(`w:right="${Math.round(style.rightIndentTwips)}"`);
    }
    if (style.firstLineIndentTwips !== undefined) {
      attrs.push(`w:firstLine="${Math.round(style.firstLineIndentTwips)}"`);
    }
    parts.push(`<w:ind ${attrs.join(' ')}/>`);
  }
  if (style.alignment) {
    parts.push(`<w:jc w:val="${escapeXml(style.alignment)}"/>`);
  }
  return parts.length > 0 ? `<w:pPr>${parts.join('')}</w:pPr>` : '';
}

export function synthesizeLongQuoteRPrXml(style: LongQuoteStyleSpec): string {
  const parts: string[] = [];
  if (style.fontAscii || style.fontEastAsia) {
    const attrs: string[] = [];
    if (style.fontAscii) attrs.push(`w:ascii="${escapeXml(style.fontAscii)}"`);
    if (style.fontEastAsia) attrs.push(`w:eastAsia="${escapeXml(style.fontEastAsia)}"`);
    if (style.fontAscii) attrs.push(`w:hAnsi="${escapeXml(style.fontAscii)}"`);
    parts.push(`<w:rFonts ${attrs.join(' ')}/>`);
  }
  if (style.bold) parts.push('<w:b/>');
  if (style.italic) parts.push('<w:i/>');
  if (style.colorHex && style.colorHex.toLowerCase() !== 'auto') {
    parts.push(`<w:color w:val="${escapeXml(normalizeColorHex(style.colorHex))}"/>`);
  }
  if (style.fontSizeHalfPt !== undefined && style.fontSizeHalfPt > 0) {
    parts.push(`<w:sz w:val="${Math.round(style.fontSizeHalfPt)}"/>`);
    parts.push(`<w:szCs w:val="${Math.round(style.fontSizeHalfPt)}"/>`);
  }
  return parts.length > 0 ? `<w:rPr>${parts.join('')}</w:rPr>` : '';
}

export async function upsertLongQuoteStyleInZip(
  zip: JSZip,
  style: LongQuoteStyleSpec,
  styleId = 'ArcLongQuote',
): Promise<void> {
  const existingStyles =
    (await zip.file('word/styles.xml')?.async('string')) ??
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="${W_NS}">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
</w:styles>`;

  const parser = new DOMParser();
  const serializer = new XMLSerializer();
  const dom = parser.parseFromString(existingStyles, 'application/xml');
  const root = dom.documentElement;
  if (!root) return;

  for (const ch of childElements(root)) {
    if (localName(ch) === 'style' && getAttr(ch, 'styleId') === styleId) {
      root.removeChild(ch);
    }
  }

  // Strip self-reference pStyle inside style definition
  const pPrXml = synthesizeLongQuotePPrXml(style, '');
  const rPrXml = synthesizeLongQuoteRPrXml(style);
  const styleXml = `<w:style xmlns:w="${W_NS}" w:type="paragraph" w:styleId="${escapeXml(styleId)}"><w:name w:val="Arc Long Quote"/><w:basedOn w:val="Normal"/>${pPrXml}${rPrXml}</w:style>`;
  const styleDoc = parser.parseFromString(styleXml, 'application/xml');
  if (styleDoc.documentElement) {
    const imported = dom.importNode
      ? dom.importNode(styleDoc.documentElement, true)
      : styleDoc.documentElement;
    root.appendChild(imported);
    zip.file('word/styles.xml', serializer.serializeToString(dom), { createFolders: false });
  }
}

export function extractLongQuoteStyleFromTemplate(
  tpl?: ExportTemplate,
): LongQuoteStyleSpec | null {
  const spec = tpl?.kind === 'word' ? tpl.word?.roleStyles.longQuote : undefined;
  if (!spec) return null;
  return {
    fontEastAsia: spec.fontEastAsia ?? DEFAULT_LONG_QUOTE_CONFIG.style.fontEastAsia,
    fontAscii: spec.fontAscii ?? DEFAULT_LONG_QUOTE_CONFIG.style.fontAscii,
    fontSizeHalfPt: spec.fontSizeHalfPt ?? DEFAULT_LONG_QUOTE_CONFIG.style.fontSizeHalfPt,
    italic: Boolean(spec.italic),
    bold: Boolean(spec.bold),
    colorHex: spec.colorHex ?? DEFAULT_LONG_QUOTE_CONFIG.style.colorHex,
    alignment:
      spec.alignment === 'distribute' ? 'both' : (spec.alignment ?? 'both'),
    leftIndentTwips: spec.leftIndentTwips ?? 720,
    rightIndentTwips: spec.rightIndentTwips ?? 360,
    firstLineIndentTwips: spec.firstLineIndentTwips ?? 0,
    spaceBeforeTwips: spec.spaceBeforeTwips ?? 120,
    spaceAfterTwips: spec.spaceAfterTwips ?? 120,
    lineSpacing: spec.lineSpacing ?? 276,
    lineRule: spec.lineRule ?? 'auto',
    leftBorderColorHex: DEFAULT_LONG_QUOTE_CONFIG.style.leftBorderColorHex,
    leftBorderSizeEighthPt: DEFAULT_LONG_QUOTE_CONFIG.style.leftBorderSizeEighthPt,
  };
}

function parsePPrXmlIntoLongQuoteStyle(pPrXml: string | undefined, target: LongQuoteStyleSpec): void {
  if (!pPrXml) return;
  try {
    const parser = new DOMParser();
    const wrapped = pPrXml.includes('xmlns:w=')
      ? pPrXml
      : pPrXml.replace(/^<w:pPr\b/, `<w:pPr xmlns:w="${W_NS}"`);
    const dom = parser.parseFromString(wrapped, 'application/xml');
    const root = dom.documentElement;
    if (!root) return;
    for (const ch of childElements(root)) {
      const ln = localName(ch);
      if (ln === 'ind') {
        const l = Number(getAttr(ch, 'left') || getAttr(ch, 'start'));
        const r = Number(getAttr(ch, 'right') || getAttr(ch, 'end'));
        const fl = Number(getAttr(ch, 'firstLine'));
        if (Number.isFinite(l)) target.leftIndentTwips = l;
        if (Number.isFinite(r)) target.rightIndentTwips = r;
        if (Number.isFinite(fl)) target.firstLineIndentTwips = fl;
      } else if (ln === 'spacing') {
        const b = Number(getAttr(ch, 'before'));
        const a = Number(getAttr(ch, 'after'));
        const line = Number(getAttr(ch, 'line'));
        const lr = getAttr(ch, 'lineRule');
        if (Number.isFinite(b)) target.spaceBeforeTwips = b;
        if (Number.isFinite(a)) target.spaceAfterTwips = a;
        if (Number.isFinite(line)) target.lineSpacing = line;
        if (lr === 'auto' || lr === 'exact' || lr === 'atLeast') target.lineRule = lr;
      } else if (ln === 'jc') {
        const val = getAttr(ch, 'val');
        if (val === 'left' || val === 'center' || val === 'right' || val === 'both') {
          target.alignment = val;
        }
      } else if (ln === 'pBdr') {
        const leftB = childElements(ch).find((b) => localName(b) === 'left');
        if (leftB) {
          const c = getAttr(leftB, 'color');
          const sz = Number(getAttr(leftB, 'sz'));
          if (c && c.toLowerCase() !== 'auto') target.leftBorderColorHex = normalizeColorHex(c);
          if (Number.isFinite(sz) && sz > 0) target.leftBorderSizeEighthPt = sz;
        }
      } else if (ln === 'shd') {
        const fill = getAttr(ch, 'fill');
        if (fill && fill.toLowerCase() !== 'auto') target.shadingFillHex = normalizeColorHex(fill);
      }
    }
  } catch {
    // ignore malformed pPr
  }
}

export async function extractLongQuoteStyleFromDocx(
  bytes: Uint8Array,
): Promise<LongQuoteStyleSpec | null> {
  const bundle = await parseDocxBytes(bytes);
  const stylesMap = bundle.stylesMap ?? {};
  const quoteRegex = /quote|quotation|引文|引用|摘录|blocktext/i;

  for (const b of bundle.blocks) {
    if (b.kind !== 'paragraph') continue;
    const styleName = b.pStyleId ? stylesMap[b.pStyleId]?.name ?? '' : '';
    const isNameHit = quoteRegex.test(`${b.pStyleId ?? ''} ${styleName}`);
    const out: LongQuoteStyleSpec = { ...DEFAULT_LONG_QUOTE_CONFIG.style };
    const styleDef = b.pStyleId ? stylesMap[b.pStyleId] : undefined;
    parsePPrXmlIntoLongQuoteStyle(styleDef?.pPrXml, out);
    parsePPrXmlIntoLongQuoteStyle(b.pPrXml, out);

    const isIndentHit = (out.leftIndentTwips ?? 0) >= 400 && (out.firstLineIndentTwips ?? 0) === 0;
    if (!isNameHit && !isIndentHit) continue;

    if (styleDef?.rPrXml || b.dominantRPrXml) {
      const parser = new DOMParser();
      for (const rawRPr of [styleDef?.rPrXml, b.dominantRPrXml]) {
        if (!rawRPr) continue;
        const wrapped = rawRPr.includes('xmlns:w=')
          ? rawRPr
          : rawRPr.replace(/^<w:rPr\b/, `<w:rPr xmlns:w="${W_NS}"`);
        const dom = parser.parseFromString(wrapped, 'application/xml');
        if (dom.documentElement) {
          const typo = parseRPrTypography(dom.documentElement);
          if (typo.fontEastAsia) out.fontEastAsia = typo.fontEastAsia;
          if (typo.fontAscii) out.fontAscii = typo.fontAscii;
          if (typo.fontSizeHalfPt) out.fontSizeHalfPt = typo.fontSizeHalfPt;
          if (typo.bold !== undefined) out.bold = typo.bold;
          if (typo.colorHex) out.colorHex = typo.colorHex;
          const iEl = childElements(dom.documentElement).find((c) => localName(c) === 'i');
          if (iEl) {
            const iv = getAttr(iEl, 'val').toLowerCase();
            out.italic = iv !== '0' && iv !== 'false';
          }
        }
      }
    }
    return out;
  }

  for (const def of Object.values(stylesMap)) {
    if (def.type !== 'paragraph') continue;
    if (!quoteRegex.test(`${def.styleId} ${def.name}`)) continue;
    const out: LongQuoteStyleSpec = { ...DEFAULT_LONG_QUOTE_CONFIG.style };
    parsePPrXmlIntoLongQuoteStyle(def.pPrXml, out);
    if (def.rPrXml) {
      const parser = new DOMParser();
      const wrapped = def.rPrXml.includes('xmlns:w=')
        ? def.rPrXml
        : def.rPrXml.replace(/^<w:rPr\b/, `<w:rPr xmlns:w="${W_NS}"`);
      const dom = parser.parseFromString(wrapped, 'application/xml');
      if (dom.documentElement) {
        const typo = parseRPrTypography(dom.documentElement);
        if (typo.fontEastAsia) out.fontEastAsia = typo.fontEastAsia;
        if (typo.fontAscii) out.fontAscii = typo.fontAscii;
        if (typo.fontSizeHalfPt) out.fontSizeHalfPt = typo.fontSizeHalfPt;
        if (typo.bold !== undefined) out.bold = typo.bold;
        if (typo.colorHex) out.colorHex = typo.colorHex;
      }
    }
    return out;
  }

  return null;
}

export type LongQuoteDetectionSource =
  | 'explicit'
  | 'docx-style'
  | 'heuristic-quoted'
  | 'heuristic-multiline'
  | 'manual';

export interface LongQuoteCandidateItem {
  blockIndex: number;
  key: string;
  plainText: string;
  excerpt: string;
  charCount: number;
  estimatedLines: number;
  sources: LongQuoteDetectionSource[];
  reasonLabel: string;
  baseCategory: 'matched' | 'suspected' | 'other';
  isLongQuote: boolean;
  overrideDecision?: LongQuoteOverrideDecision;
}

export interface LongQuoteAnalysisResult {
  items: LongQuoteCandidateItem[];
  matchedItems: LongQuoteCandidateItem[];
  suspectedItems: LongQuoteCandidateItem[];
  otherItems: LongQuoteCandidateItem[];
  effectiveBlockIndices: Set<number>;
  excludedExplicitBlockIndices: Set<number>;
}

function isDocxQuoteParagraphEntry(
  entry: DocxBlockStyleEntry,
  stylesMap: DocxStyleSidecar['stylesMap'],
): boolean {
  if (entry.kind !== 'paragraph') return false;
  const styleName = entry.pStyleId ? stylesMap[entry.pStyleId]?.name ?? '' : '';
  const label = `${entry.pStyleId ?? ''} ${styleName}`.toLowerCase();
  if (/quote|quotation|引文|引用|摘录|blocktext/.test(label)) {
    return true;
  }
  const pPr = entry.pPrXml ?? (entry.pStyleId ? stylesMap[entry.pStyleId]?.pPrXml : undefined);
  if (!pPr) return false;
  if (/<(?:w:)?numPr\b/.test(pPr)) return false;
  const indMatch = pPr.match(/<(?:w:)?ind\b([^>]*)/);
  if (!indMatch) return false;
  const attrs = indMatch[1];
  const leftM = attrs.match(/\b(?:w:)?(?:left|start)="(\d+)"/);
  const firstM = attrs.match(/\b(?:w:)?firstLine="(\d+)"/);
  const leftTwips = leftM ? Number(leftM[1]) : 0;
  const firstTwips = firstM ? Number(firstM[1]) : 0;
  return leftTwips >= 400 && firstTwips === 0;
}

function checkQuotationWrapped(text: string): { isQuoted: boolean; coverageRatio: number } {
  const t = text.trim();
  if (!t) return { isQuoted: false, coverageRatio: 0 };
  const pairs: Array<[string, string]> = [
    ['“', '”'],
    ['"', '"'],
    ['「', '」'],
    ['『', '』'],
    ['‘', '’'],
  ];
  for (const [open, close] of pairs) {
    if (t.startsWith(open) && (t.endsWith(close) || t.slice(0, -1).endsWith(close))) {
      return { isQuoted: true, coverageRatio: 1 };
    }
  }
  let quotedChars = 0;
  for (const m of t.matchAll(/“[^”]{10,}”|"[^"]{10,}"|「[^」]{10,}」|『[^』]{10,}』/g)) {
    quotedChars += m[0].length;
  }
  const ratio = quotedChars / Math.max(1, t.length);
  return { isQuoted: ratio >= 0.65, coverageRatio: ratio };
}

export function analyzeLongQuotes(params: {
  bodyText: string;
  format: EditorFormat;
  config?: LongQuoteConfig;
  styleSidecar?: DocxStyleSidecar;
  docxQuoteKeys?: Set<string>;
  overrides?: Record<string, LongQuoteOverrideDecision>;
}): LongQuoteAnalysisResult {
  const config = params.config ?? DEFAULT_LONG_QUOTE_CONFIG;
  const overrides = params.overrides ?? {};
  const rawBlocks = normalizeBodyLines(params.bodyText);
  const parsedBlocks: ParsedEditBlock[] = [];
  for (const raw of rawBlocks) {
    const blk = classifyEditedBlock(raw, params.format);
    if (blk) parsedBlocks.push(blk);
  }

  const docxQuoteKeys = new Set<string>(params.docxQuoteKeys ?? []);
  if (params.styleSidecar) {
    const occByNorm = new Map<string, number>();
    for (const sb of params.styleSidecar.blocks) {
      if (sb.kind !== 'paragraph') continue;
      const norm = sb.plainText.replace(/\s+/g, ' ').trim();
      const occ = occByNorm.get(norm) ?? 0;
      occByNorm.set(norm, occ + 1);
      if (isDocxQuoteParagraphEntry(sb, params.styleSidecar.stylesMap)) {
        docxQuoteKeys.add(computeLongQuoteParagraphKey(sb.plainText, occ));
      }
    }
  }

  const items: LongQuoteCandidateItem[] = [];
  const matchedItems: LongQuoteCandidateItem[] = [];
  const suspectedItems: LongQuoteCandidateItem[] = [];
  const otherItems: LongQuoteCandidateItem[] = [];
  const effectiveBlockIndices = new Set<number>();
  const excludedExplicitBlockIndices = new Set<number>();

  const charsPerLine = Math.max(12, config.estimatedCharsPerLine || 35);
  const occCounts = new Map<string, number>();

  for (let i = 0; i < parsedBlocks.length; i++) {
    const blk = parsedBlocks[i];
    if (blk.kind !== 'paragraph') continue;
    const plain = blk.content.trim();
    if (!plain) continue;

    const norm = plain.replace(/\s+/g, ' ').trim();
    const occ = occCounts.get(norm) ?? 0;
    occCounts.set(norm, occ + 1);
    const key = computeLongQuoteParagraphKey(plain, occ);

    const charCount = plain.replace(/\s+/g, '').length;
    const explicitLines = plain.split('\n').length;
    const estimatedLines = Math.max(explicitLines, Math.ceil(charCount / charsPerLine));

    const sources: LongQuoteDetectionSource[] = [];
    const reasons: string[] = [];

    if (config.detectExplicitSyntax && blk.isQuote) {
      sources.push('explicit');
      reasons.push(params.format === 'markdown' ? 'Markdown > 引文' : 'LaTeX quote 环境');
    }
    if (config.detectDocxQuoteStyle && docxQuoteKeys.has(key)) {
      sources.push('docx-style');
      reasons.push('原文档引文样式');
    }

    if (config.detectHeuristic) {
      const { isQuoted } = checkQuotationWrapped(plain);
      const meetsLength =
        charCount >= config.heuristicMinChars || estimatedLines >= config.heuristicMinLines;
      if (isQuoted && meetsLength) {
        sources.push('heuristic-quoted');
        reasons.push(`引号包裹 · ${charCount}字/${estimatedLines}行`);
      } else if (!config.heuristicRequireQuotes && estimatedLines >= config.heuristicMinLines) {
        sources.push('heuristic-multiline');
        reasons.push(`多行段落 · ${charCount}字/${estimatedLines}行`);
      }
    }

    const hasConfirmedSource =
      sources.includes('explicit') || sources.includes('docx-style');
    const hasHeuristicSource =
      sources.includes('heuristic-quoted') || sources.includes('heuristic-multiline');

    const baseCategory: LongQuoteCandidateItem['baseCategory'] = hasConfirmedSource
      ? 'matched'
      : hasHeuristicSource
        ? 'suspected'
        : 'other';

    const overrideDecision = overrides[key];
    let isLongQuote = false;
    if (config.enabled) {
      if (overrideDecision === 'include') isLongQuote = true;
      else if (overrideDecision === 'exclude') isLongQuote = false;
      else isLongQuote = baseCategory === 'matched';
    }

    if (isLongQuote) {
      effectiveBlockIndices.add(i);
      if (overrideDecision === 'include' && sources.length === 0) {
        sources.push('manual');
        reasons.push('手动补选');
      }
    } else if (blk.isQuote && overrideDecision === 'exclude') {
      excludedExplicitBlockIndices.add(i);
    }

    const item: LongQuoteCandidateItem = {
      blockIndex: i,
      key,
      plainText: plain,
      excerpt: plain.length > 120 ? `${plain.slice(0, 120)}…` : plain,
      charCount,
      estimatedLines,
      sources,
      reasonLabel: reasons.join(' · ') || `${charCount}字 · 约${estimatedLines}行`,
      baseCategory,
      isLongQuote,
      overrideDecision,
    };

    items.push(item);
    if (isLongQuote) {
      matchedItems.push(item);
    } else if (baseCategory === 'suspected' && overrideDecision !== 'exclude') {
      suspectedItems.push(item);
    } else {
      otherItems.push(item);
    }
  }

  return {
    items,
    matchedItems,
    suspectedItems,
    otherItems,
    effectiveBlockIndices,
    excludedExplicitBlockIndices,
  };
}

export function applyLongQuotesToLatex(
  latexText: string,
  analysis: LongQuoteAnalysisResult,
): string {
  const rawBlocks = normalizeBodyLines(latexText);
  const out: string[] = [];
  let parsedIdx = 0;

  for (const raw of rawBlocks) {
    const blk = classifyEditedBlock(raw, 'latex');
    if (!blk) {
      out.push(raw);
      continue;
    }
    const curIdx = parsedIdx++;
    if (blk.kind === 'paragraph') {
      if (analysis.effectiveBlockIndices.has(curIdx)) {
        if (blk.isQuote) {
          out.push(raw);
        } else {
          out.push(`\\begin{quote}\n${blk.content}\n\\end{quote}`);
        }
        continue;
      }
      if (analysis.excludedExplicitBlockIndices.has(curIdx) && blk.isQuote) {
        out.push(blk.content);
        continue;
      }
    }
    out.push(raw);
  }

  return out.join('\n\n');
}
