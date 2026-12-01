import type JSZip from 'jszip';
import type {
  DocumentLayoutSidecar,
  DocumentSectionConfig,
  DocumentTocConfig,
  DocxSectionBreakType,
  EditorFormat,
  HeaderFooterSlotConfig,
  PageMarginsMm,
  PageNumberConfig,
  PageNumberFormat,
  PageOrientation,
  PagePaperSize,
} from '../../types/archive';

export const DEFAULT_SECTION_ID = 'sec-default';
const W_NS = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const R_NS = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const REL_NS = 'http://schemas.openxmlformats.org/package/2006/relationships';
const HDR_REL_TYPE = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/header';
const FTR_REL_TYPE = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer';
const SETTINGS_REL_TYPE = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/settings';
const HDR_CONTENT_TYPE = 'application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml';
const FTR_CONTENT_TYPE = 'application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml';
const SETTINGS_CONTENT_TYPE = 'application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml';

const TWIPS_PER_MM = 56.6929133858;

function escapeXml(str: string): string {
  return str
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/g, '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

export function createDefaultMarginsMm(): PageMarginsMm {
  return {
    top: 25.4,
    bottom: 25.4,
    left: 31.7,
    right: 31.7,
    header: 15,
    footer: 17.5,
  };
}

export function createDefaultHeaderSlot(): HeaderFooterSlotConfig {
  return {
    left: '',
    center: '',
    right: '',
    showRule: true,
  };
}

export function createDefaultFooterSlot(): HeaderFooterSlotConfig {
  return {
    left: '',
    center: '',
    right: '',
    showRule: false,
  };
}

export function createDefaultPageNumberConfig(): PageNumberConfig {
  return {
    enabled: true,
    format: 'decimal',
    restartNumbering: false,
    startAt: 1,
    position: 'footer-center',
    template: '{PAGE}',
  };
}

export function createDefaultSectionConfig(
  id: string = DEFAULT_SECTION_ID,
  overrides: Partial<DocumentSectionConfig> = {},
): DocumentSectionConfig {
  return {
    id,
    breakType: 'nextPage',
    orientation: 'portrait',
    paperSize: 'A4',
    marginsMm: createDefaultMarginsMm(),
    linkToPrevious: id !== DEFAULT_SECTION_ID,
    differentFirstPage: false,
    differentOddEven: false,
    headerDefault: createDefaultHeaderSlot(),
    footerDefault: createDefaultFooterSlot(),
    pageNumber: createDefaultPageNumberConfig(),
    customized: false,
    ...overrides,
  };
}

export function createDefaultTocConfig(id: string = 'toc-1', isZh = true): DocumentTocConfig {
  return {
    id,
    title: isZh ? '目录' : 'Table of Contents',
    minLevel: 1,
    maxLevel: 3,
    showPageNumbers: true,
    hyperlinks: true,
    tabLeader: 'dot',
  };
}

function normalizeSectionBreakType(raw?: string): DocxSectionBreakType {
  if (raw === 'continuous' || raw === 'evenPage' || raw === 'oddPage' || raw === 'nextPage') {
    return raw;
  }
  return 'nextPage';
}

export type StructureAnchorKind = 'page-break' | 'section-break' | 'toc';

export interface ParsedStructureAnchor {
  kind: StructureAnchorKind;
  id?: string;
  breakType?: DocxSectionBreakType;
  minLevel?: number;
  maxLevel?: number;
  raw: string;
}

export interface ScannedStructureAnchor extends ParsedStructureAnchor {
  lineIndex: number;
  fromOffset: number;
  toOffset: number;
}

export function parseStructureAnchorLine(line: string): ParsedStructureAnchor | null {
  const trimmed = line.trim();
  if (!trimmed) return null;

  if (
    /^<!--\s*arc:page-break\s*-->$/i.test(trimmed) ||
    /^\\(?:newpage|clearpage)\b$/.test(trimmed) ||
    /^%\s*arc:page-break\b$/i.test(trimmed)
  ) {
    return { kind: 'page-break', raw: trimmed };
  }

  const mdSec = trimmed.match(/^<!--\s*arc:section-break(?:\s+([^>]*?))?\s*-->$/i);
  const texSec = !mdSec ? trimmed.match(/^%\s*arc:section-break(?:\s+(.*))?$/i) : null;
  const secMatch = mdSec ?? texSec;
  if (secMatch) {
    const attrs = secMatch[1] ?? '';
    const idM = attrs.match(/\bid="([^"]+)"/i);
    const typeM = attrs.match(/\btype="([^"]+)"/i);
    return {
      kind: 'section-break',
      id: idM?.[1],
      breakType: normalizeSectionBreakType(typeM?.[1]),
      raw: trimmed,
    };
  }

  const mdToc = trimmed.match(/^<!--\s*arc:toc(?:\s+([^>]*?))?\s*-->$/i);
  const texToc = !mdToc ? trimmed.match(/^%\s*arc:toc(?:\s+(.*))?$/i) : null;
  if (mdToc || texToc) {
    const attrs = (mdToc ?? texToc)?.[1] ?? '';
    const idM = attrs.match(/\bid="([^"]+)"/i);
    const levelsM = attrs.match(/\blevels="(\d)-(\d)"/i);
    const minLevel = levelsM ? Math.min(6, Math.max(1, Number(levelsM[1]))) : undefined;
    const maxLevel = levelsM ? Math.min(6, Math.max(minLevel ?? 1, Number(levelsM[2]))) : undefined;
    return {
      kind: 'toc',
      id: idM?.[1] || 'toc-1',
      minLevel,
      maxLevel,
      raw: trimmed,
    };
  }
  if (/^\\tableofcontents\b/.test(trimmed)) {
    return {
      kind: 'toc',
      id: 'toc-1',
      raw: trimmed,
    };
  }

  return null;
}

export function buildPageBreakAnchor(format: EditorFormat): string {
  return format === 'markdown' ? '<!-- arc:page-break -->' : '\\newpage';
}

export function buildSectionBreakAnchor(
  id: string,
  breakType: DocxSectionBreakType,
  format: EditorFormat,
): string {
  return format === 'markdown'
    ? `<!-- arc:section-break id="${id}" type="${breakType}" -->`
    : `% arc:section-break id="${id}" type="${breakType}"`;
}

export function buildTocAnchor(id: string, format: EditorFormat): string {
  return format === 'markdown'
    ? `<!-- arc:toc id="${id}" -->`
    : `% arc:toc id="${id}"`;
}

export function scanDocumentStructureAnchors(bodyText: string): ScannedStructureAnchor[] {
  const anchors: ScannedStructureAnchor[] = [];
  const lines = bodyText.split('\n');
  let offset = 0;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const parsed = parseStructureAnchorLine(line);
    if (parsed) {
      anchors.push({
        ...parsed,
        lineIndex: i,
        fromOffset: offset,
        toOffset: offset + line.length,
      });
    }
    offset += line.length + 1;
  }
  return anchors;
}

export function ensureDocumentLayoutSidecar(
  sidecar: DocumentLayoutSidecar | undefined,
  bodyText: string,
  isZh = true,
): DocumentLayoutSidecar {
  const anchors = scanDocumentStructureAnchors(bodyText);
  const existingSections = new Map<string, DocumentSectionConfig>();
  for (const s of sidecar?.sections ?? []) {
    existingSections.set(s.id, s);
  }
  const existingTocs = new Map<string, DocumentTocConfig>();
  for (const t of sidecar?.tocBlocks ?? []) {
    existingTocs.set(t.id, t);
  }

  const orderedSections: DocumentSectionConfig[] = [];
  const seenSecIds = new Set<string>();

  const defaultSec = existingSections.get(DEFAULT_SECTION_ID) ?? createDefaultSectionConfig(DEFAULT_SECTION_ID);
  orderedSections.push(defaultSec);
  seenSecIds.add(DEFAULT_SECTION_ID);

  let autoSecIdx = 2;
  for (const a of anchors) {
    if (a.kind !== 'section-break') continue;
    const sid = a.id || `sec-auto-${autoSecIdx++}`;
    if (seenSecIds.has(sid)) continue;
    seenSecIds.add(sid);
    const existing = existingSections.get(sid);
    if (existing) {
      orderedSections.push(
        a.breakType && existing.breakType !== a.breakType && !existing.customized
          ? { ...existing, breakType: a.breakType }
          : existing,
      );
    } else {
      orderedSections.push(
        createDefaultSectionConfig(sid, {
          breakType: a.breakType ?? 'nextPage',
        }),
      );
    }
  }

  for (const s of sidecar?.sections ?? []) {
    if (!seenSecIds.has(s.id)) {
      seenSecIds.add(s.id);
      orderedSections.push(s);
    }
  }

  const orderedTocs: DocumentTocConfig[] = [];
  const seenTocIds = new Set<string>();
  for (const a of anchors) {
    if (a.kind !== 'toc') continue;
    const tid = a.id || 'toc-1';
    if (seenTocIds.has(tid)) continue;
    seenTocIds.add(tid);
    const existing = existingTocs.get(tid);
    if (existing) {
      orderedTocs.push(existing);
    } else {
      const def = createDefaultTocConfig(tid, isZh);
      orderedTocs.push({
        ...def,
        ...(a.minLevel !== undefined ? { minLevel: a.minLevel } : {}),
        ...(a.maxLevel !== undefined ? { maxLevel: a.maxLevel } : {}),
      });
    }
  }
  for (const t of sidecar?.tocBlocks ?? []) {
    if (!seenTocIds.has(t.id)) {
      seenTocIds.add(t.id);
      orderedTocs.push(t);
    }
  }

  return {
    sections: orderedSections,
    tocBlocks: orderedTocs,
  };
}

export function generateNextSectionId(
  bodyText: string,
  sidecar?: DocumentLayoutSidecar,
): string {
  const used = new Set<string>([DEFAULT_SECTION_ID]);
  for (const s of sidecar?.sections ?? []) used.add(s.id);
  for (const a of scanDocumentStructureAnchors(bodyText)) {
    if (a.kind === 'section-break' && a.id) used.add(a.id);
  }
  let n = 2;
  while (used.has(`sec-${n}`)) n++;
  return `sec-${n}`;
}

export function generateNextTocId(
  bodyText: string,
  sidecar?: DocumentLayoutSidecar,
): string {
  const used = new Set<string>();
  for (const t of sidecar?.tocBlocks ?? []) used.add(t.id);
  for (const a of scanDocumentStructureAnchors(bodyText)) {
    if (a.kind === 'toc' && a.id) used.add(a.id);
  }
  let n = 1;
  while (used.has(`toc-${n}`)) n++;
  return `toc-${n}`;
}

export interface TocHeadingEntry {
  level: number;
  text: string;
  lineIndex: number;
  offset: number;
}

export function extractDocumentHeadingsForToc(
  bodyText: string,
  format: EditorFormat,
  minLevel = 1,
  maxLevel = 3,
): TocHeadingEntry[] {
  const lo = Math.min(6, Math.max(1, minLevel));
  const hi = Math.min(6, Math.max(lo, maxLevel));
  const out: TocHeadingEntry[] = [];
  const lines = bodyText.split('\n');
  let offset = 0;
  let inCodeFence = false;

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const trimmed = line.trim();
    if (trimmed.startsWith('```')) {
      inCodeFence = !inCodeFence;
      offset += line.length + 1;
      continue;
    }
    if (!inCodeFence) {
      let level = 0;
      let title = '';
      if (format === 'markdown') {
        const m = trimmed.match(/^(#{1,6})\s+(.+)$/);
        if (m) {
          level = m[1].length;
          title = m[2].replace(/\s+#+\s*$/, '').trim();
        }
      } else {
        const m = trimmed.match(
          /^\\(section|subsection|subsubsection|paragraph|subparagraph)\*?\{(.+)\}$/,
        );
        if (m) {
          const map: Record<string, number> = {
            section: 1,
            subsection: 2,
            subsubsection: 3,
            paragraph: 4,
            subparagraph: 5,
          };
          level = map[m[1]] ?? 1;
          title = m[2].trim();
        }
      }
      if (level >= lo && level <= hi && title) {
        out.push({ level, text: title, lineIndex: i, offset });
      }
    }
    offset += line.length + 1;
  }

  return out;
}

export function removeAnchorFromText(
  bodyText: string,
  fromOffset: number,
  toOffset: number,
): string {
  const safeFrom = Math.max(0, Math.min(bodyText.length, fromOffset));
  let safeTo = Math.max(safeFrom, Math.min(bodyText.length, toOffset));
  if (safeTo < bodyText.length && bodyText[safeTo] === '\n') {
    safeTo += 1;
  }
  const before = bodyText.slice(0, safeFrom);
  const after = bodyText.slice(safeTo);
  return (before + after).replace(/\n{3,}/g, '\n\n').replace(/^\n+/, '').replace(/\n+$/, '');
}

export function updateSectionBreakAnchorType(
  bodyText: string,
  sectionId: string,
  nextBreakType: DocxSectionBreakType,
  format: EditorFormat,
): string {
  const lines = bodyText.split('\n');
  let changed = false;
  const updated = lines.map((line) => {
    const parsed = parseStructureAnchorLine(line);
    if (parsed?.kind === 'section-break' && parsed.id === sectionId) {
      changed = true;
      return buildSectionBreakAnchor(sectionId, nextBreakType, format);
    }
    return line;
  });
  return changed ? updated.join('\n') : bodyText;
}

export function formatPageNumberSample(format: PageNumberFormat, num = 1): string {
  const n = Math.max(1, Math.floor(num));
  switch (format) {
    case 'none':
      return '';
    case 'lowerRoman':
      return toRoman(n).toLowerCase();
    case 'upperRoman':
      return toRoman(n);
    case 'lowerLetter':
      return String.fromCharCode(97 + ((n - 1) % 26));
    case 'upperLetter':
      return String.fromCharCode(65 + ((n - 1) % 26));
    default:
      return String(n);
  }
}

function toRoman(num: number): string {
  const vals: Array<[number, string]> = [
    [1000, 'M'],
    [900, 'CM'],
    [500, 'D'],
    [400, 'CD'],
    [100, 'C'],
    [90, 'XC'],
    [50, 'L'],
    [40, 'XL'],
    [10, 'X'],
    [9, 'IX'],
    [5, 'V'],
    [4, 'IV'],
    [1, 'I'],
  ];
  let rem = num;
  let res = '';
  for (const [v, s] of vals) {
    while (rem >= v) {
      res += s;
      rem -= v;
    }
  }
  return res || 'I';
}

export function hasCustomizedLayoutSections(sidecar?: DocumentLayoutSidecar): boolean {
  if (!sidecar || !Array.isArray(sidecar.sections)) return false;
  return sidecar.sections.some((s) => Boolean(s.customized));
}

// ============================================================================
// OOXML Synthesis & Parsing Helpers
// ============================================================================

export function mmToTwips(mm: number): number {
  return Math.max(0, Math.round(mm * TWIPS_PER_MM));
}

export function twipsToMm(twips: number): number {
  return Math.round((twips / TWIPS_PER_MM) * 10) / 10;
}

export function getPaperDimensionsTwips(
  paperSize: PagePaperSize,
  orientation: PageOrientation,
  customWidthMm?: number,
  customHeightMm?: number,
): { widthTwips: number; heightTwips: number; orient?: 'landscape' } {
  let w = 11906;
  let h = 16838;
  if (paperSize === 'Letter') {
    w = 12240;
    h = 15840;
  } else if (paperSize === 'B5') {
    w = 10319;
    h = 14571;
  } else if (paperSize === 'custom') {
    w = mmToTwips(customWidthMm && customWidthMm > 20 ? customWidthMm : 210);
    h = mmToTwips(customHeightMm && customHeightMm > 20 ? customHeightMm : 297);
  }
  if (orientation === 'landscape') {
    return {
      widthTwips: Math.max(w, h),
      heightTwips: Math.min(w, h),
      orient: 'landscape',
    };
  }
  return {
    widthTwips: Math.min(w, h),
    heightTwips: Math.max(w, h),
  };
}

function hasAnySlotText(slot?: HeaderFooterSlotConfig): boolean {
  if (!slot) return false;
  return Boolean(slot.left.trim() || slot.center.trim() || slot.right.trim());
}

export function resolveEffectiveSlotWithPageNumber(
  kind: 'header' | 'footer',
  variant: 'default' | 'first' | 'even',
  section: DocumentSectionConfig,
): HeaderFooterSlotConfig {
  const base: HeaderFooterSlotConfig =
    variant === 'first'
      ? (kind === 'header' ? section.headerFirst : section.footerFirst) ??
        (kind === 'header' ? createDefaultHeaderSlot() : createDefaultFooterSlot())
      : variant === 'even'
        ? (kind === 'header' ? section.headerEven : section.footerEven) ??
          (kind === 'header' ? section.headerDefault : section.footerDefault)
        : kind === 'header'
          ? section.headerDefault
          : section.footerDefault;

  const pn = section.pageNumber;
  if (!pn.enabled || pn.format === 'none' || pn.position === 'custom') {
    return { ...base };
  }

  // Standard thesis convention: when differentFirstPage is active and the first page slot
  // was left empty, do not auto-inject page numbers onto the first page.
  if (variant === 'first' && section.differentFirstPage) {
    return { ...base };
  }

  const companionHdr =
    variant === 'even'
      ? section.headerEven ?? section.headerDefault
      : section.headerDefault;
  const companionFtr =
    variant === 'even'
      ? section.footerEven ?? section.footerDefault
      : section.footerDefault;
  const alreadyHasPageToken =
    companionHdr.left.includes('{PAGE}') ||
    companionHdr.center.includes('{PAGE}') ||
    companionHdr.right.includes('{PAGE}') ||
    companionFtr.left.includes('{PAGE}') ||
    companionFtr.center.includes('{PAGE}') ||
    companionFtr.right.includes('{PAGE}');
  if (alreadyHasPageToken) {
    return { ...base };
  }

  const token = pn.template?.trim() || '{PAGE}';
  const out = { ...base };
  if (kind === 'footer') {
    if (pn.position === 'footer-center' && !out.center.trim()) out.center = token;
    else if (pn.position === 'footer-right' && !out.right.trim()) out.right = token;
    else if (pn.position === 'footer-left' && !out.left.trim()) out.left = token;
  } else {
    if (pn.position === 'header-right' && !out.right.trim()) out.right = token;
    else if (pn.position === 'header-center' && !out.center.trim()) out.center = token;
  }
  return out;
}

function buildFieldRunsXml(fieldName: 'PAGE' | 'NUMPAGES'): string {
  return (
    '<w:r><w:fldChar w:fldCharType="begin"/></w:r>' +
    `<w:r><w:instrText xml:space="preserve"> ${fieldName} </w:instrText></w:r>` +
    '<w:r><w:fldChar w:fldCharType="separate"/></w:r>' +
    '<w:r><w:t>1</w:t></w:r>' +
    '<w:r><w:fldChar w:fldCharType="end"/></w:r>'
  );
}

function renderSlotTextRunsXml(
  text: string,
  meta: { title?: string; sectionLabel?: string },
): string {
  const expanded = text
    .replace(/\{TITLE\}/g, meta.title?.trim() || 'Document')
    .replace(/\{SECTION\}/g, meta.sectionLabel?.trim() || '');
  const parts = expanded.split(/(\{PAGE\}|\{NUMPAGES\})/g);
  let xml = '';
  for (const part of parts) {
    if (!part) continue;
    if (part === '{PAGE}') {
      xml += buildFieldRunsXml('PAGE');
    } else if (part === '{NUMPAGES}') {
      xml += buildFieldRunsXml('NUMPAGES');
    } else {
      xml += `<w:r><w:t xml:space="preserve">${escapeXml(part)}</w:t></w:r>`;
    }
  }
  return xml;
}

export function buildHeaderFooterXml(
  partKind: 'hdr' | 'ftr',
  slot: HeaderFooterSlotConfig,
  contentWidthTwips: number,
  meta: { title?: string; sectionLabel?: string } = {},
): string {
  const rootTag = partKind === 'hdr' ? 'w:hdr' : 'w:ftr';
  const styleId = partKind === 'hdr' ? 'Header' : 'Footer';
  const safeWidth = Math.max(2400, contentWidthTwips);
  const centerTab = Math.floor(safeWidth / 2);
  const hasContent = hasAnySlotText(slot);
  const showRule =
    hasContent &&
    (partKind === 'hdr' ? slot.showRule !== false : slot.showRule === true);
  const pBdr = showRule
    ? partKind === 'hdr'
      ? '<w:pBdr><w:bottom w:val="single" w:sz="6" w:space="1" w:color="444444"/></w:pBdr>'
      : '<w:pBdr><w:top w:val="single" w:sz="6" w:space="1" w:color="444444"/></w:pBdr>'
    : '';
  const tabs = `<w:tabs><w:tab w:val="center" w:pos="${centerTab}"/><w:tab w:val="right" w:pos="${safeWidth}"/></w:tabs>`;
  const pPr = `<w:pPr><w:pStyle w:val="${styleId}"/>${pBdr}${tabs}</w:pPr>`;

  const runs: string[] = [];
  if (slot.left.trim()) {
    runs.push(renderSlotTextRunsXml(slot.left, meta));
  }
  if (slot.center.trim() || slot.right.trim()) {
    runs.push('<w:r><w:tab/></w:r>');
    if (slot.center.trim()) {
      runs.push(renderSlotTextRunsXml(slot.center, meta));
    }
  }
  if (slot.right.trim()) {
    runs.push('<w:r><w:tab/></w:r>');
    runs.push(renderSlotTextRunsXml(slot.right, meta));
  }

  return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<${rootTag} xmlns:w="${W_NS}" xmlns:r="${R_NS}">
  <w:p>${pPr}${runs.join('')}</w:p>
</${rootTag}>`;
}

export interface SectionHeaderFooterRef {
  type: 'default' | 'first' | 'even';
  rId: string;
}

export function buildSectPrXml(
  section: DocumentSectionConfig,
  refs: {
    headerRefs: SectionHeaderFooterRef[];
    footerRefs: SectionHeaderFooterRef[];
  },
  includeBreakType: boolean,
): string {
  const parts: string[] = [];
  for (const hr of refs.headerRefs) {
    parts.push(`<w:headerReference w:type="${hr.type}" r:id="${escapeXml(hr.rId)}"/>`);
  }
  for (const fr of refs.footerRefs) {
    parts.push(`<w:footerReference w:type="${fr.type}" r:id="${escapeXml(fr.rId)}"/>`);
  }
  if (includeBreakType) {
    parts.push(`<w:type w:val="${section.breakType}"/>`);
  }

  const dim = getPaperDimensionsTwips(
    section.paperSize,
    section.orientation,
    section.customWidthMm,
    section.customHeightMm,
  );
  const orientAttr = dim.orient ? ` w:orient="${dim.orient}"` : '';
  parts.push(`<w:pgSz w:w="${dim.widthTwips}" w:h="${dim.heightTwips}"${orientAttr}/>`);

  const m = section.marginsMm;
  parts.push(
    `<w:pgMar w:top="${mmToTwips(m.top)}" w:right="${mmToTwips(m.right)}" w:bottom="${mmToTwips(m.bottom)}" w:left="${mmToTwips(m.left)}" w:header="${mmToTwips(m.header)}" w:footer="${mmToTwips(m.footer)}" w:gutter="0"/>`,
  );

  if (section.pageNumber.format !== 'none') {
    const startAttr = section.pageNumber.restartNumbering
      ? ` w:start="${Math.max(0, Math.floor(section.pageNumber.startAt))}"`
      : '';
    parts.push(`<w:pgNumType w:fmt="${section.pageNumber.format}"${startAttr}/>`);
  }

  parts.push('<w:cols w:space="720"/>');
  if (section.differentFirstPage) {
    parts.push('<w:titlePg/>');
  }
  parts.push('<w:docGrid w:type="lines" w:linePitch="312"/>');
  return `<w:sectPr>${parts.join('')}</w:sectPr>`;
}

export function buildTocFieldXml(
  tocConfig: DocumentTocConfig,
  headings: TocHeadingEntry[],
): string {
  const lo = Math.min(6, Math.max(1, tocConfig.minLevel));
  const hi = Math.min(6, Math.max(lo, tocConfig.maxLevel));
  const titleXml = tocConfig.title.trim()
    ? `<w:p><w:pPr><w:pStyle w:val="TOCHeading"/><w:jc w:val="center"/></w:pPr><w:r><w:rPr><w:b/><w:sz w:val="32"/></w:rPr><w:t xml:space="preserve">${escapeXml(tocConfig.title.trim())}</w:t></w:r></w:p>`
    : '';

  const instr = ` TOC \\o "${lo}-${hi}"${tocConfig.hyperlinks ? ' \\h' : ''} \\z${!tocConfig.showPageNumbers ? ' \\n' : ''} \\u `;
  const previewItems = headings.filter((h) => h.level >= lo && h.level <= hi);
  const previewRuns =
    previewItems.length > 0
      ? previewItems
          .map((h, idx) => {
            const indent = '  '.repeat(Math.max(0, h.level - lo));
            const line = `${indent}${h.text}`;
            return (
              `<w:r><w:t xml:space="preserve">${escapeXml(line)}</w:t></w:r>` +
              (idx < previewItems.length - 1 ? '<w:r><w:br/></w:r>' : '')
            );
          })
          .join('')
      : '<w:r><w:t xml:space="preserve">右键更新域以刷新目录 / Update field to refresh TOC</w:t></w:r>';

  return (
    titleXml +
    `<w:p><w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve">${escapeXml(instr)}</w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r>${previewRuns}<w:r><w:fldChar w:fldCharType="end"/></w:r></w:p>`
  );
}

function allocateNextRId(relsXml: string): string {
  const used = new Set<number>();
  for (const m of relsXml.matchAll(/\bId="rId(\d+)"/g)) {
    used.add(Number(m[1]));
  }
  let n = 1;
  while (used.has(n)) n++;
  return `rId${n}`;
}

async function appendDocRel(
  zip: JSZip,
  type: string,
  target: string,
): Promise<string> {
  const relsPath = 'word/_rels/document.xml.rels';
  let relsXml =
    (await zip.file(relsPath)?.async('string')) ??
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Relationships xmlns="${REL_NS}"></Relationships>`;
  const rId = allocateNextRId(relsXml);
  const relTag = `<Relationship Id="${rId}" Type="${type}" Target="${escapeXml(target)}"/>`;
  if (relsXml.includes('</Relationships>')) {
    relsXml = relsXml.replace('</Relationships>', `  ${relTag}\n</Relationships>`);
  }
  zip.file(relsPath, relsXml, { createFolders: false });
  return rId;
}

async function ensureContentTypeOverride(
  zip: JSZip,
  partName: string,
  contentType: string,
): Promise<void> {
  const ctPath = '[Content_Types].xml';
  let ctXml = await zip.file(ctPath)?.async('string');
  if (!ctXml) return;
  const norm = partName.startsWith('/') ? partName : `/${partName}`;
  if (!ctXml.includes(`PartName="${norm}"`) && ctXml.includes('</Types>')) {
    ctXml = ctXml.replace(
      '</Types>',
      `  <Override PartName="${norm}" ContentType="${contentType}"/>\n</Types>`,
    );
    zip.file(ctPath, ctXml, { createFolders: false });
  }
}

export async function ensureSettingsXmlFlags(
  zip: JSZip,
  flags: { updateFields: boolean; evenAndOddHeaders: boolean },
): Promise<void> {
  if (!flags.updateFields && !flags.evenAndOddHeaders) return;
  const settingsPath = 'word/settings.xml';
  let settingsXml =
    (await zip.file(settingsPath)?.async('string')) ??
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<w:settings xmlns:w="${W_NS}"/>`;

  if (/\/>$/.test(settingsXml.trim())) {
    settingsXml = settingsXml.replace(/<w:settings([^>]*)\/>/, '<w:settings$1></w:settings>');
  }

  if (flags.evenAndOddHeaders && !/<(?:w:)?evenAndOddHeaders\b/.test(settingsXml)) {
    settingsXml = settingsXml.replace('</w:settings>', '  <w:evenAndOddHeaders/>\n</w:settings>');
  }
  if (flags.updateFields && !/<(?:w:)?updateFields\b/.test(settingsXml)) {
    settingsXml = settingsXml.replace(
      '</w:settings>',
      '  <w:updateFields w:val="true"/>\n</w:settings>',
    );
  }

  zip.file(settingsPath, settingsXml, { createFolders: false });
  await ensureContentTypeOverride(zip, '/word/settings.xml', SETTINGS_CONTENT_TYPE);

  const relsXml = (await zip.file('word/_rels/document.xml.rels')?.async('string')) ?? '';
  if (!relsXml.includes('relationships/settings')) {
    await appendDocRel(zip, SETTINGS_REL_TYPE, 'settings.xml');
  }
}

export async function registerSectionHeaderFooterParts(
  zip: JSZip,
  section: DocumentSectionConfig,
  sectionIdx: number,
  isFirstSection: boolean,
  meta: { title?: string } = {},
): Promise<{
  headerRefs: SectionHeaderFooterRef[];
  footerRefs: SectionHeaderFooterRef[];
  hasPageFields: boolean;
}> {
  if (!isFirstSection && section.linkToPrevious) {
    return { headerRefs: [], footerRefs: [], hasPageFields: false };
  }

  const dim = getPaperDimensionsTwips(
    section.paperSize,
    section.orientation,
    section.customWidthMm,
    section.customHeightMm,
  );
  const contentWidthTwips = Math.max(
    2400,
    dim.widthTwips - mmToTwips(section.marginsMm.left) - mmToTwips(section.marginsMm.right),
  );

  const variants: Array<'default' | 'first' | 'even'> = ['default'];
  if (section.differentFirstPage) variants.push('first');
  if (section.differentOddEven) variants.push('even');

  const headerRefs: SectionHeaderFooterRef[] = [];
  const footerRefs: SectionHeaderFooterRef[] = [];
  let hasPageFields = false;
  const sectionMeta = {
    title: meta.title,
    sectionLabel: section.label || (sectionIdx === 0 ? '正文' : `第 ${sectionIdx + 1} 节`),
  };

  for (const variant of variants) {
    const hdrSlot = resolveEffectiveSlotWithPageNumber('header', variant, section);
    if (hasAnySlotText(hdrSlot) || variant === 'first') {
      if (hdrSlot.left.includes('{PAGE}') || hdrSlot.center.includes('{PAGE}') || hdrSlot.right.includes('{PAGE}') || hdrSlot.left.includes('{NUMPAGES}') || hdrSlot.center.includes('{NUMPAGES}') || hdrSlot.right.includes('{NUMPAGES}')) {
        hasPageFields = true;
      }
      const target = `arc_header_${sectionIdx}_${variant}.xml`;
      const xml = buildHeaderFooterXml('hdr', hdrSlot, contentWidthTwips, sectionMeta);
      zip.file(`word/${target}`, xml, { createFolders: false });
      await ensureContentTypeOverride(zip, `/word/${target}`, HDR_CONTENT_TYPE);
      const rId = await appendDocRel(zip, HDR_REL_TYPE, target);
      headerRefs.push({ type: variant, rId });
    }

    const ftrSlot = resolveEffectiveSlotWithPageNumber('footer', variant, section);
    if (hasAnySlotText(ftrSlot) || variant === 'first') {
      if (ftrSlot.left.includes('{PAGE}') || ftrSlot.center.includes('{PAGE}') || ftrSlot.right.includes('{PAGE}') || ftrSlot.left.includes('{NUMPAGES}') || ftrSlot.center.includes('{NUMPAGES}') || ftrSlot.right.includes('{NUMPAGES}')) {
        hasPageFields = true;
      }
      const target = `arc_footer_${sectionIdx}_${variant}.xml`;
      const xml = buildHeaderFooterXml('ftr', ftrSlot, contentWidthTwips, sectionMeta);
      zip.file(`word/${target}`, xml, { createFolders: false });
      await ensureContentTypeOverride(zip, `/word/${target}`, FTR_CONTENT_TYPE);
      const rId = await appendDocRel(zip, FTR_REL_TYPE, target);
      footerRefs.push({ type: variant, rId });
    }
  }

  return { headerRefs, footerRefs, hasPageFields };
}

function normalizePageNumFormat(raw?: string): PageNumberFormat {
  switch (raw) {
    case 'decimal':
    case 'lowerRoman':
    case 'upperRoman':
    case 'lowerLetter':
    case 'upperLetter':
      return raw;
    default:
      return 'decimal';
  }
}

export function parseSectPrToSectionConfig(
  sectPrXml: string,
  id: string,
  opts: {
    headerTextByRId?: Record<string, string>;
    footerTextByRId?: Record<string, string>;
    evenAndOddHeaders?: boolean;
    isFirstSection?: boolean;
  } = {},
): DocumentSectionConfig {
  const base = createDefaultSectionConfig(id);
  if (!sectPrXml) return base;

  const typeM = sectPrXml.match(/<(?:w:)?type\b[^>]*\b(?:w:)?val="([^"]+)"/);
  const breakType = normalizeSectionBreakType(typeM?.[1]);

  let orientation: PageOrientation = 'portrait';
  let paperSize: PagePaperSize = 'A4';
  let customWidthMm: number | undefined;
  let customHeightMm: number | undefined;

  const pgSzM = sectPrXml.match(/<(?:w:)?pgSz\b([^>]*)\/?>/);
  if (pgSzM) {
    const attrs = pgSzM[1];
    const wM = attrs.match(/\b(?:w:)?w="(\d+)"/);
    const hM = attrs.match(/\b(?:w:)?h="(\d+)"/);
    const oM = attrs.match(/\b(?:w:)?orient="([^"]+)"/);
    const w = wM ? Number(wM[1]) : 11906;
    const h = hM ? Number(hM[1]) : 16838;
    if (oM?.[1] === 'landscape' || w > h) {
      orientation = 'landscape';
    }
    const minSide = Math.min(w, h);
    const maxSide = Math.max(w, h);
    if (Math.abs(minSide - 11906) < 120 && Math.abs(maxSide - 16838) < 120) {
      paperSize = 'A4';
    } else if (Math.abs(minSide - 12240) < 120 && Math.abs(maxSide - 15840) < 120) {
      paperSize = 'Letter';
    } else if (Math.abs(minSide - 10319) < 120 && Math.abs(maxSide - 14571) < 120) {
      paperSize = 'B5';
    } else {
      paperSize = 'custom';
      customWidthMm = twipsToMm(minSide);
      customHeightMm = twipsToMm(maxSide);
    }
  }

  const marginsMm = createDefaultMarginsMm();
  const pgMarM = sectPrXml.match(/<(?:w:)?pgMar\b([^>]*)\/?>/);
  if (pgMarM) {
    const attrs = pgMarM[1];
    const readTwips = (k: string) => {
      const m = attrs.match(new RegExp(`\\b(?:w:)?${k}="(\\d+)"`));
      return m ? twipsToMm(Number(m[1])) : undefined;
    };
    marginsMm.top = readTwips('top') ?? marginsMm.top;
    marginsMm.bottom = readTwips('bottom') ?? marginsMm.bottom;
    marginsMm.left = readTwips('left') ?? marginsMm.left;
    marginsMm.right = readTwips('right') ?? marginsMm.right;
    marginsMm.header = readTwips('header') ?? marginsMm.header;
    marginsMm.footer = readTwips('footer') ?? marginsMm.footer;
  }

  const pageNumber = createDefaultPageNumberConfig();
  const pgNumM = sectPrXml.match(/<(?:w:)?pgNumType\b([^>]*)\/?>/);
  if (pgNumM) {
    const fmtM = pgNumM[1].match(/\b(?:w:)?fmt="([^"]+)"/);
    const startM = pgNumM[1].match(/\b(?:w:)?start="(\d+)"/);
    if (fmtM) pageNumber.format = normalizePageNumFormat(fmtM[1]);
    if (startM) {
      pageNumber.restartNumbering = true;
      pageNumber.startAt = Number(startM[1]);
    }
  }

  const differentFirstPage = /<(?:w:)?titlePg\b/.test(sectPrXml);
  const differentOddEven = Boolean(opts.evenAndOddHeaders);

  const headerDefault = createDefaultHeaderSlot();
  const footerDefault = createDefaultFooterSlot();
  let headerFirst: HeaderFooterSlotConfig | undefined;
  let footerFirst: HeaderFooterSlotConfig | undefined;
  let headerEven: HeaderFooterSlotConfig | undefined;
  let footerEven: HeaderFooterSlotConfig | undefined;
  let hasOwnRefs = false;

  for (const m of sectPrXml.matchAll(/<(?:w:)?headerReference\b([^>]*)\/?>/g)) {
    hasOwnRefs = true;
    const type = m[1].match(/\b(?:w:)?type="([^"]+)"/)?.[1] ?? 'default';
    const rId = m[1].match(/\b(?:r:)?id="([^"]+)"/)?.[1] ?? '';
    const txt = opts.headerTextByRId?.[rId] ?? '';
    if (type === 'first') headerFirst = { left: '', center: txt, right: '', showRule: true };
    else if (type === 'even') headerEven = { left: '', center: txt, right: '', showRule: true };
    else headerDefault.center = txt;
  }

  for (const m of sectPrXml.matchAll(/<(?:w:)?footerReference\b([^>]*)\/?>/g)) {
    hasOwnRefs = true;
    const type = m[1].match(/\b(?:w:)?type="([^"]+)"/)?.[1] ?? 'default';
    const rId = m[1].match(/\b(?:r:)?id="([^"]+)"/)?.[1] ?? '';
    const txt = opts.footerTextByRId?.[rId] ?? '';
    if (type === 'first') footerFirst = { left: '', center: txt, right: '', showRule: false };
    else if (type === 'even') footerEven = { left: '', center: txt, right: '', showRule: false };
    else footerDefault.center = txt;
  }

  return {
    ...base,
    breakType,
    orientation,
    paperSize,
    ...(customWidthMm !== undefined ? { customWidthMm } : {}),
    ...(customHeightMm !== undefined ? { customHeightMm } : {}),
    marginsMm,
    linkToPrevious: opts.isFirstSection ? false : !hasOwnRefs,
    differentFirstPage,
    differentOddEven,
    headerDefault,
    footerDefault,
    ...(headerFirst ? { headerFirst } : {}),
    ...(footerFirst ? { footerFirst } : {}),
    ...(headerEven ? { headerEven } : {}),
    ...(footerEven ? { footerEven } : {}),
    pageNumber,
    customized: false,
  };
}

// ============================================================================
// LaTeX Layout Emitter
// ============================================================================

function escapeLatexHeaderToken(s: string): string {
  return s
    .replace(/\{PAGE\}/g, '\\thepage{}')
    .replace(/\{NUMPAGES\}/g, '\\pageref{LastPage}')
    .replace(/([&%$#_])/g, '\\$1');
}

function latexPageNumberStyle(fmt: PageNumberFormat): string {
  switch (fmt) {
    case 'lowerRoman':
      return 'roman';
    case 'upperRoman':
      return 'Roman';
    case 'lowerLetter':
      return 'alph';
    case 'upperLetter':
      return 'Alph';
    case 'none':
      return 'gobble';
    default:
      return 'arabic';
  }
}

function buildLatexSectionCommands(
  section: DocumentSectionConfig,
  meta: { title?: string },
  requiredPackages: Set<string>,
): string[] {
  const cmds: string[] = [];
  if (!section.customized) return cmds;

  const m = section.marginsMm;
  requiredPackages.add('geometry');
  cmds.push(`\\newgeometry{top=${m.top}mm,bottom=${m.bottom}mm,left=${m.left}mm,right=${m.right}mm}`);

  const hdr = resolveEffectiveSlotWithPageNumber('header', 'default', section);
  const ftr = resolveEffectiveSlotWithPageNumber('footer', 'default', section);
  const sectionLabel = section.label || '';
  const expand = (val: string) =>
    escapeLatexHeaderToken(
      val
        .replace(/\{TITLE\}/g, meta.title?.trim() || 'Document')
        .replace(/\{SECTION\}/g, sectionLabel),
    );

  const hasCustomHF =
    hasAnySlotText(hdr) ||
    hasAnySlotText(ftr) ||
    section.pageNumber.enabled;
  if (hasCustomHF) {
    requiredPackages.add('fancyhdr');
    if (
      hdr.left.includes('{NUMPAGES}') ||
      hdr.center.includes('{NUMPAGES}') ||
      hdr.right.includes('{NUMPAGES}') ||
      ftr.left.includes('{NUMPAGES}') ||
      ftr.center.includes('{NUMPAGES}') ||
      ftr.right.includes('{NUMPAGES}')
    ) {
      requiredPackages.add('lastpage');
    }
    cmds.push('\\pagestyle{fancy}');
    cmds.push('\\fancyhf{}');
    if (hdr.left.trim()) cmds.push(`\\fancyhead[L]{${expand(hdr.left)}}`);
    if (hdr.center.trim()) cmds.push(`\\fancyhead[C]{${expand(hdr.center)}}`);
    if (hdr.right.trim()) cmds.push(`\\fancyhead[R]{${expand(hdr.right)}}`);
    if (ftr.left.trim()) cmds.push(`\\fancyfoot[L]{${expand(ftr.left)}}`);
    if (ftr.center.trim()) cmds.push(`\\fancyfoot[C]{${expand(ftr.center)}}`);
    if (ftr.right.trim()) cmds.push(`\\fancyfoot[R]{${expand(ftr.right)}}`);
    cmds.push(
      `\\renewcommand{\\headrulewidth}{${hasAnySlotText(hdr) && hdr.showRule !== false ? '0.4pt' : '0pt'}}`,
    );
    cmds.push(
      `\\renewcommand{\\footrulewidth}{${hasAnySlotText(ftr) && ftr.showRule === true ? '0.4pt' : '0pt'}}`,
    );
  }

  if (section.pageNumber.enabled) {
    cmds.push(`\\pagenumbering{${latexPageNumberStyle(section.pageNumber.format)}}`);
    if (section.pageNumber.restartNumbering) {
      cmds.push(`\\setcounter{page}{${Math.max(1, Math.floor(section.pageNumber.startAt))}}`);
    }
  } else {
    cmds.push('\\pagenumbering{gobble}');
  }

  return cmds;
}

export function applyDocumentLayoutToLatex(
  bodyTex: string,
  layoutSidecar?: DocumentLayoutSidecar,
  meta: { title?: string } = {},
): { bodyTex: string; requiredPackages: string[] } {
  const requiredPackages = new Set<string>();
  const ensured = ensureDocumentLayoutSidecar(layoutSidecar, bodyTex);
  const sectionMap = new Map(ensured.sections.map((s) => [s.id, s]));
  const tocMap = new Map(ensured.tocBlocks.map((t) => [t.id, t]));

  const lines = bodyTex.split('\n');
  const out: string[] = [];
  let inLandscape = false;

  const firstSection = sectionMap.get(DEFAULT_SECTION_ID);
  if (firstSection?.customized) {
    out.push(...buildLatexSectionCommands(firstSection, meta, requiredPackages));
    if (firstSection.orientation === 'landscape') {
      requiredPackages.add('pdflscape');
      out.push('\\begin{landscape}');
      inLandscape = true;
    }
  }

  for (const line of lines) {
    const parsed = parseStructureAnchorLine(line);
    if (!parsed) {
      out.push(line);
      continue;
    }

    if (parsed.kind === 'page-break') {
      out.push('\\newpage');
      continue;
    }

    if (parsed.kind === 'toc') {
      const tocCfg = tocMap.get(parsed.id || 'toc-1') ?? createDefaultTocConfig(parsed.id || 'toc-1');
      const hi = Math.min(6, Math.max(1, tocCfg.maxLevel));
      if (hi !== 3) {
        out.push(`\\setcounter{tocdepth}{${hi}}`);
      }
      if (tocCfg.title.trim()) {
        out.push(`\\renewcommand{\\contentsname}{${escapeLatexHeaderToken(tocCfg.title.trim())}}`);
      }
      out.push('\\tableofcontents');
      continue;
    }

    if (parsed.kind === 'section-break') {
      const sec = parsed.id ? sectionMap.get(parsed.id) : undefined;
      const breakType = sec?.breakType ?? parsed.breakType ?? 'nextPage';
      if (inLandscape && (!sec || !sec.customized || sec.orientation !== 'landscape')) {
        out.push('\\end{landscape}');
        inLandscape = false;
      }

      if (breakType === 'oddPage') {
        out.push('\\cleardoublepage');
      } else if (breakType === 'continuous') {
        out.push(`% arc:section-break id="${parsed.id ?? ''}" type="continuous"`);
      } else {
        out.push('\\clearpage');
      }

      if (sec?.customized) {
        out.push(...buildLatexSectionCommands(sec, meta, requiredPackages));
        if (sec.orientation === 'landscape' && !inLandscape) {
          requiredPackages.add('pdflscape');
          out.push('\\begin{landscape}');
          inLandscape = true;
        }
      }
    }
  }

  if (inLandscape) {
    out.push('\\end{landscape}');
  }

  return {
    bodyTex: out.join('\n'),
    requiredPackages: Array.from(requiredPackages),
  };
}

export function injectLatexRequiredPackages(
  fullTex: string,
  requiredPackages: string[],
): string {
  if (!requiredPackages.length) return fullTex;
  const missing = requiredPackages.filter((pkg) => {
    const escaped = pkg.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    return !new RegExp(`\\\\usepackage(?:\\[[^\\]]*\\])?\\{[^}]*\\b${escaped}\\b[^}]*\\}`).test(
      fullTex,
    );
  });
  if (missing.length === 0) return fullTex;
  const pkgLines = missing.map((p) => `\\usepackage{${p}}`).join('\n');
  if (/\\begin\{document\}/.test(fullTex)) {
    return fullTex.replace(/\\begin\{document\}/, `${pkgLines}\n\n\\begin{document}`);
  }
  return `${pkgLines}\n${fullTex}`;
}
