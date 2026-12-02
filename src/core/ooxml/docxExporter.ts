import JSZip from 'jszip';
import { diffChars, diffWordsWithSpace } from 'diff';
import {
  DOMParser,
  XMLSerializer,
  type Element as XmlElement,
  type Node as XmlNode,
} from '@xmldom/xmldom';
import { latexToOmmlXml } from './ommlToLatex';
import { base64ToUint8, extractBodyWithCoverIndex, parseDocxBytes, sliceBodyChildXmls } from './docxParser';
import {
  applyCorePropertiesToZip,
  migrateCoverResourcesAcrossPackages,
  migratePackageXmlNodes,
  resolveExportSemanticRoles,
  synthesizePPrXml,
  synthesizeRPrXml,
  upsertTemplateStylesInZip,
} from './templateEngine';
import {
  analyzeLongQuotes,
  buildStyledTableXml,
  classifyEditedBlock,
  DEFAULT_LONG_QUOTE_CONFIG,
  getAllTableStylePresets,
  normalizeBodyLines,
  synthesizeLongQuotePPrXml,
  synthesizeLongQuoteRPrXml,
  upsertLongQuoteStyleInZip,
  upsertTableStyleInZip,
  type ParsedEditBlock,
} from './tableQuoteEngine';
import type {
  CitationSidecarEntry,
  DocumentLayoutSidecar,
  DocumentSectionConfig,
  DocxBlockStyleEntry,
  DocxCoreProperties,
  DocxSectionBreakEntry,
  DocxSectionBreakType,
  DocxStyleSidecar,
  DocxStyledRun,
  EditorFormat,
  ExportCoverPolicy,
  ExportPaperLanguage,
  ExportTemplate,
  LongQuoteConfig,
  LongQuoteOverrideDecision,
  LongQuoteStyleSpec,
  ResolvedPaperLanguage,
  TableStylePreset,
  WordParagraphRoleKey,
  WordParagraphStyleSpec,
  WorkTitleExportDecision,
} from '../../types/archive';
import {
  applyKeywordPrefixBoldToOoxml,
  detectKeywordLabelPrefix,
  emitTypographyRunsXml,
  mergeRPrXml,
  normalizeSmartQuotesAcrossSegments,
  postProcessOoxmlNodeTypography,
  resolveBlockQuoteLanguage,
  resolveBodyTypographyFonts,
  resolveEffectivePaperLanguage,
  W_NS,
  type InlineFormatFlags,
  type RunTypographyOptions,
} from './exportTypography';
import { applyWorkTitlesToBlockText, applyWorkTitlesToOoxml } from './exportWorkTitles';
import {
  buildSectPrXml,
  buildTocFieldXml,
  createDefaultSectionConfig,
  createDefaultTocConfig,
  DEFAULT_SECTION_ID,
  ensureDocumentLayoutSidecar,
  ensureSettingsXmlFlags,
  extractDocumentHeadingsForToc,
  hasCustomizedLayoutSections,
  registerSectionHeaderFooterParts,
  type TocHeadingEntry,
} from './documentLayoutEngine';

export interface ExportDocxParams {
  baseDocxBase64?: string;
  coverXmlNodes: string[];
  bodyText: string;
  format: EditorFormat;
  citationsSidecar: CitationSidecarEntry[];
  sectionBreaksSidecar?: DocxSectionBreakEntry[];
  layoutSidecar?: DocumentLayoutSidecar;
  styleSidecar?: DocxStyleSidecar;
  mode: 'clean' | 'redline';
  baselineText?: string;
  author?: string;
  title?: string;
  exportTemplate?: ExportTemplate;
  templateBaseDocxBase64?: string;
  coverPolicy?: ExportCoverPolicy;
  corePropertiesOverride?: DocxCoreProperties;
  tableStylePresets?: TableStylePreset[];
  tablePresetOverrides?: Record<string, string>;
  longQuoteConfig?: LongQuoteConfig;
  longQuoteOverrides?: Record<string, LongQuoteOverrideDecision>;
  paperLanguage?: ExportPaperLanguage;
  workTitleDecisions?: WorkTitleExportDecision[];
}

function escapeXml(str: string): string {
  // Strip illegal XML 1.0 control chars (keeping \t, \n, \r)
  const sanitized = str.replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/g, '');
  return sanitized
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function localName(node: XmlNode | null | undefined): string {
  if (!node) return '';
  const el = node as XmlElement;
  return el.localName || (el.nodeName ? el.nodeName.replace(/^.*:/, '') : '');
}

function childElements(node: XmlNode): XmlElement[] {
  const out: XmlElement[] = [];
  for (let i = 0; i < node.childNodes.length; i++) {
    const ch = node.childNodes[i];
    if (ch.nodeType === 1) out.push(ch as XmlElement);
  }
  return out;
}

function makeRunXml(text: string, rPrXml?: string): string {
  const rPr = rPrXml || '';
  return `<w:r>${rPr}<w:t xml:space="preserve">${escapeXml(text)}</w:t></w:r>`;
}

type StyledToken =
  | { kind: 'math'; latex: string }
  | { kind: 'citation'; placeholder: string }
  | { kind: 'footnote'; id: string }
  | { kind: 'text'; text: string; fmt: InlineFormatFlags };

function tokenizeInlineContent(
  text: string,
  format: EditorFormat,
): StyledToken[] {
  const tokens: StyledToken[] = [];
  const pattern =
    format === 'markdown'
      ? /(\$[^$\n]+\$|\[@(?:zotero|endnote):\d{3}\]|\[\^fn\d+\]|\*\*\*[^*\n]+\*\*\*|\*\*[^*\n]+\*\*|~~[^~\n]+~~|\*[^*\n]+\*)/g
      : /(\$[^$\n]+\$|\[@(?:zotero|endnote):\d{3}\]|\[\^fn\d+\]|\\textbf\{[^{}]+\}|\\(?:textit|emph)\{[^{}]+\})/g;

  let lastIndex = 0;
  for (const match of text.matchAll(pattern)) {
    const idx = match.index ?? 0;
    if (idx > lastIndex) {
      tokens.push({
        kind: 'text',
        text: text.slice(lastIndex, idx),
        fmt: {},
      });
    }
    const raw = match[0];
    if (raw.startsWith('$') && raw.endsWith('$')) {
      tokens.push({ kind: 'math', latex: raw.slice(1, -1) });
    } else if (/^\[@(?:zotero|endnote):\d{3}\]$/.test(raw)) {
      tokens.push({ kind: 'citation', placeholder: raw });
    } else if (/^\[\^fn(\d+)\]$/.test(raw)) {
      const m = raw.match(/^\[\^fn(\d+)\]$/);
      if (m) tokens.push({ kind: 'footnote', id: m[1] });
    } else if (format === 'markdown' && raw.startsWith('***') && raw.endsWith('***')) {
      tokens.push({ kind: 'text', text: raw.slice(3, -3), fmt: { bold: true, italic: true } });
    } else if (format === 'markdown' && raw.startsWith('**') && raw.endsWith('**')) {
      tokens.push({ kind: 'text', text: raw.slice(2, -2), fmt: { bold: true } });
    } else if (format === 'markdown' && raw.startsWith('~~') && raw.endsWith('~~')) {
      tokens.push({ kind: 'text', text: raw.slice(2, -2), fmt: { strike: true } });
    } else if (format === 'markdown' && raw.startsWith('*') && raw.endsWith('*')) {
      tokens.push({ kind: 'text', text: raw.slice(1, -1), fmt: { italic: true } });
    } else if (format === 'latex' && raw.startsWith('\\textbf{')) {
      tokens.push({ kind: 'text', text: raw.slice(8, -1), fmt: { bold: true } });
    } else if (format === 'latex' && raw.startsWith('\\textit{')) {
      tokens.push({ kind: 'text', text: raw.slice(8, -1), fmt: { italic: true } });
    } else if (format === 'latex' && raw.startsWith('\\emph{')) {
      tokens.push({ kind: 'text', text: raw.slice(6, -1), fmt: { italic: true } });
    }
    lastIndex = idx + raw.length;
  }

  if (lastIndex < text.length) {
    tokens.push({ kind: 'text', text: text.slice(lastIndex), fmt: {} });
  }
  return tokens;
}

/**
 * Maps each character in `editedPlain` back to the best original `<w:rPr>` XML
 * from `originalRuns` via character-level diffing, so unchanged words keep exact
 * original fonts/colors/bold/italic and inserted words inherit neighboring run styles.
 */
function buildCharRPrLookup(
  originalRuns: DocxStyledRun[],
  editedPlain: string,
  fallbackRPrXml?: string,
): Array<string | undefined> {
  if (editedPlain.length === 0) return [];
  if (originalRuns.length === 0) {
    return new Array<string | undefined>(editedPlain.length).fill(fallbackRPrXml);
  }

  let origText = '';
  const origCharRPr: Array<string | undefined> = [];
  for (const run of originalRuns) {
    for (let i = 0; i < run.text.length; i++) {
      origText += run.text[i];
      origCharRPr.push(run.rPrXml ?? fallbackRPrXml);
    }
  }

  if (origText === editedPlain) {
    return origCharRPr;
  }

  const out: Array<string | undefined> = [];
  const diffs = diffChars(origText, editedPlain);
  let origCursor = 0;

  for (const part of diffs) {
    if (part.removed) {
      origCursor += part.value.length;
      continue;
    }
    if (part.added) {
      const inherited =
        origCharRPr[Math.max(0, Math.min(origCharRPr.length - 1, origCursor - 1))] ??
        origCharRPr[Math.min(origCharRPr.length - 1, origCursor)] ??
        fallbackRPrXml;
      for (let i = 0; i < part.value.length; i++) {
        out.push(inherited);
      }
      continue;
    }
    for (let i = 0; i < part.value.length; i++) {
      out.push(origCharRPr[origCursor] ?? fallbackRPrXml);
      origCursor += 1;
    }
  }

  return out;
}

function normalizeInlineTextPreservingTokens(
  content: string,
  format: EditorFormat,
): string {
  const tokens = tokenizeInlineContent(content, format);
  if (tokens.length === 0) return content;
  const segs = tokens.map((t) => ({
    text:
      t.kind === 'text'
        ? t.text
        : t.kind === 'math'
          ? `$${t.latex}$`
          : t.kind === 'citation'
            ? t.placeholder
            : `[^fn${t.id}]`,
    convertible: t.kind === 'text',
  }));
  const normalized = normalizeSmartQuotesAcrossSegments(segs, format);
  return tokens
    .map((t, i) => {
      if (t.kind === 'math') return `$${t.latex}$`;
      if (t.kind === 'citation') return t.placeholder;
      if (t.kind === 'footnote') return `[^fn${t.id}]`;
      const inner = normalized[i] ?? t.text;
      if (format === 'markdown') {
        if (t.fmt.bold) return `**${inner}**`;
        if (t.fmt.strike) return `~~${inner}~~`;
        if (t.fmt.italic) return `*${inner}*`;
      } else if (format === 'latex') {
        if (t.fmt.bold) return `\\textbf{${inner}}`;
        if (t.fmt.italic) return `\\textit{${inner}}`;
      }
      return inner;
    })
    .join('');
}

function renderStyledInlineToOoxml(
  content: string,
  format: EditorFormat,
  citationMap: Map<string, CitationSidecarEntry>,
  originalRuns: DocxStyledRun[],
  defaultRPrXml?: string,
  hasFootnotesPart = true,
  typographyOpts?: RunTypographyOptions,
): string {
  const tokens = tokenizeInlineContent(content, format);
  if (tokens.length === 0) {
    return makeRunXml('', defaultRPrXml);
  }

  // Reconstruct flat plain string of all inline tokens so char offsets align with originalRuns
  const origLengths = tokens.map((t) => {
    if (t.kind === 'text') return t.text.length;
    if (t.kind === 'math') return t.latex.length + 2;
    if (t.kind === 'citation') return t.placeholder.length;
    return `[^fn${t.id}]`.length;
  });
  const flatStr = tokens
    .map((t) => {
      if (t.kind === 'text') return t.text;
      if (t.kind === 'math') return `$${t.latex}$`;
      if (t.kind === 'citation') return t.placeholder;
      return `[^fn${t.id}]`;
    })
    .join('');

  const charRPr = buildCharRPrLookup(originalRuns, flatStr, defaultRPrXml);

  if (typographyOpts?.quoteLang) {
    const normalizedSegs = normalizeSmartQuotesAcrossSegments(
      tokens.map((t) => ({
        text:
          t.kind === 'text'
            ? t.text
            : t.kind === 'math'
              ? `$${t.latex}$`
              : t.kind === 'citation'
                ? t.placeholder
                : `[^fn${t.id}]`,
        convertible: t.kind === 'text',
      })),
      format,
    );
    for (let k = 0; k < tokens.length; k++) {
      const tok = tokens[k];
      if (tok.kind === 'text') {
        tok.text = normalizedSegs[k] ?? tok.text;
      }
    }
  }

  let cursor = 0;
  let xml = '';

  for (let tokIdx = 0; tokIdx < tokens.length; tokIdx++) {
    const tok = tokens[tokIdx];
    const origLen = origLengths[tokIdx];
    if (tok.kind === 'math') {
      cursor += origLen;
      xml += latexToOmmlXml(tok.latex, false);
      continue;
    }
    if (tok.kind === 'citation') {
      cursor += origLen;
      if (citationMap.has(tok.placeholder)) {
        const rawCitXml = citationMap.get(tok.placeholder)!.rawXml;
        xml += typographyOpts
          ? postProcessOoxmlNodeTypography(rawCitXml, {
              ...typographyOpts,
              normalizeQuotes: false,
              quoteWesternFont: typographyOpts.diacriticWesternFont,
            })
          : rawCitXml;
      } else {
        xml += makeRunXml(tok.placeholder, defaultRPrXml);
      }
      continue;
    }
    if (tok.kind === 'footnote') {
      cursor += origLen;
      if (hasFootnotesPart) {
        xml += `<w:r><w:rPr><w:rStyle w:val="FootnoteReference"/></w:rPr><w:footnoteReference w:id="${escapeXml(tok.id)}"/></w:r>`;
      } else {
        xml += makeRunXml(`[^fn${tok.id}]`, defaultRPrXml);
      }
      continue;
    }

    if (tok.text.length === 0) {
      cursor += origLen;
      continue;
    }

    // Group contiguous characters sharing identical merged <w:rPr>
    const maxOffset = Math.max(0, origLen - 1);
    let segStart = 0;
    let curRPr = mergeRPrXml(charRPr[cursor] ?? defaultRPrXml, tok.fmt);
    for (let i = 1; i <= tok.text.length; i++) {
      const nextRPr =
        i < tok.text.length
          ? mergeRPrXml(
              charRPr[cursor + Math.min(i, maxOffset)] ?? defaultRPrXml,
              tok.fmt,
            )
          : '__END__';
      if (nextRPr !== curRPr) {
        const segText = tok.text.slice(segStart, i);
        xml += typographyOpts
          ? emitTypographyRunsXml(segText, curRPr || undefined, typographyOpts)
          : makeRunXml(segText, curRPr || undefined);
        segStart = i;
        curRPr = nextRPr;
      }
    }
    cursor += origLen;
  }

  return xml || makeRunXml('', defaultRPrXml);
}

function bigramSimilarity(a: string, b: string): number {
  const s1 = a.trim();
  const s2 = b.trim();
  if (!s1 || !s2) return 0;
  if (s1 === s2) return 1;
  if (s1.length < 2 || s2.length < 2) {
    return s1 === s2 ? 1 : 0;
  }
  const set1 = new Set<string>();
  for (let i = 0; i < s1.length - 1; i++) set1.add(s1.slice(i, i + 2));
  let hits = 0;
  let total2 = 0;
  for (let i = 0; i < s2.length - 1; i++) {
    total2++;
    if (set1.has(s2.slice(i, i + 2))) hits++;
  }
  return (2 * hits) / Math.max(1, set1.size + total2);
}

function alignBlocksToSidecar(
  editedBlocks: ParsedEditBlock[],
  sidecarBlocks: DocxBlockStyleEntry[],
): Array<DocxBlockStyleEntry | undefined> {
  const matches: Array<DocxBlockStyleEntry | undefined> = new Array(editedBlocks.length).fill(
    undefined,
  );
  if (sidecarBlocks.length === 0) return matches;

  const usedSidecar = new Set<number>();
  const matchedSidecarIndex: number[] = new Array(editedBlocks.length).fill(-1);

  // Pass 1: Exact text match in order
  let minSidecarIdx = 0;
  for (let i = 0; i < editedBlocks.length; i++) {
    const eb = editedBlocks[i];
    for (let j = minSidecarIdx; j < sidecarBlocks.length; j++) {
      if (usedSidecar.has(j)) continue;
      const sb = sidecarBlocks[j];
      if (sb.kind !== eb.kind) continue;
      if (
        sb.originalBlockText === eb.trimmed ||
        (sb.kind !== 'table' && sb.plainText === eb.content)
      ) {
        matches[i] = sb;
        matchedSidecarIndex[i] = j;
        usedSidecar.add(j);
        minSidecarIdx = j + 1;
        break;
      }
    }
  }

  // Pass 2: Similarity match between anchor bounds
  for (let i = 0; i < editedBlocks.length; i++) {
    if (matches[i]) continue;
    const eb = editedBlocks[i];
    let prevAnchor = -1;
    for (let k = i - 1; k >= 0; k--) {
      if (matchedSidecarIndex[k] >= 0) {
        prevAnchor = matchedSidecarIndex[k];
        break;
      }
    }
    let nextAnchor = sidecarBlocks.length;
    for (let k = i + 1; k < editedBlocks.length; k++) {
      if (matchedSidecarIndex[k] >= 0) {
        nextAnchor = matchedSidecarIndex[k];
        break;
      }
    }

    let bestScore = 0.28;
    let bestJ = -1;
    for (let j = prevAnchor + 1; j < nextAnchor; j++) {
      if (usedSidecar.has(j)) continue;
      const sb = sidecarBlocks[j];
      if (sb.kind !== eb.kind) continue;
      const score = Math.max(
        bigramSimilarity(eb.trimmed, sb.originalBlockText),
        bigramSimilarity(eb.content, sb.plainText),
      );
      if (score > bestScore) {
        bestScore = score;
        bestJ = j;
      }
    }

    if (bestJ >= 0) {
      matches[i] = sidecarBlocks[bestJ];
      matchedSidecarIndex[i] = bestJ;
      usedSidecar.add(bestJ);
    }
  }

  // Pass 3: Positional slot fallback for completely rewritten paragraphs at the same slot
  for (let i = 0; i < editedBlocks.length; i++) {
    if (matches[i]) continue;
    const eb = editedBlocks[i];
    let prevAnchor = -1;
    for (let k = i - 1; k >= 0; k--) {
      if (matchedSidecarIndex[k] >= 0) {
        prevAnchor = matchedSidecarIndex[k];
        break;
      }
    }
    let nextAnchor = sidecarBlocks.length;
    for (let k = i + 1; k < editedBlocks.length; k++) {
      if (matchedSidecarIndex[k] >= 0) {
        nextAnchor = matchedSidecarIndex[k];
        break;
      }
    }
    for (let j = prevAnchor + 1; j < nextAnchor; j++) {
      if (!usedSidecar.has(j) && sidecarBlocks[j].kind === eb.kind) {
        matches[i] = sidecarBlocks[j];
        matchedSidecarIndex[i] = j;
        usedSidecar.add(j);
        break;
      }
    }
  }

  return matches;
}

/**
 * Updates an original Word `<w:tbl>` XML with edited Markdown table cell contents
 * while preserving original `<w:tblPr>`, `<w:tblGrid>`, `<w:trPr>`, `<w:tcPr>` (borders/shading/widths),
 * and cell paragraph/run formatting.
 */
function patchOriginalTableXml(
  rawTableXml: string,
  editedRows: string[][],
  format: EditorFormat,
  citationMap: Map<string, CitationSidecarEntry>,
  hasFootnotesPart = true,
  typographyOpts?: RunTypographyOptions,
): string | null {
  try {
    const parser = new DOMParser();
    const serializer = new XMLSerializer();
    const wrappedXml = rawTableXml.includes('xmlns:w=')
      ? rawTableXml
      : `<w:document xmlns:w="${W_NS}" xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture" xmlns:v="urn:schemas-microsoft-com:vml" xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml">${rawTableXml}</w:document>`;
    const doc = parser.parseFromString(wrappedXml, 'application/xml');
    const tblEl =
      localName(doc.documentElement) === 'tbl'
        ? doc.documentElement
        : doc.documentElement
          ? childElements(doc.documentElement).find((c) => localName(c) === 'tbl')
          : undefined;
    if (!tblEl || localName(tblEl) !== 'tbl') return null;

    const origTrs = childElements(tblEl).filter((c) => localName(c) === 'tr');
    if (origTrs.length === 0) return null;

    const firstTrCols = childElements(origTrs[0]).filter((c) => localName(c) === 'tc').length;
    const colCount = Math.max(1, ...editedRows.map((r) => r.length), firstTrCols);
    const colW = Math.max(800, Math.floor(9000 / colCount));

    // Ensure mandatory <w:tblPr> exists before <w:tblGrid> and <w:tr>
    let tblPrEl = childElements(tblEl).find((c) => localName(c) === 'tblPr');
    if (!tblPrEl) {
      const tblPrDoc = parser.parseFromString(
        `<w:tblPr xmlns:w="${W_NS}"><w:tblW w:w="5000" w:type="pct"/></w:tblPr>`,
        'application/xml',
      );
      if (tblPrDoc.documentElement) {
        const importedTblPr = doc.importNode
          ? (doc.importNode(tblPrDoc.documentElement, true) as XmlElement)
          : tblPrDoc.documentElement;
        const firstElem = childElements(tblEl)[0] ?? null;
        tblEl.insertBefore(importedTblPr, firstElem);
        tblPrEl = importedTblPr;
      }
    }

    // Ensure mandatory <w:tblGrid> exists right after <w:tblPr> and before first <w:tr>
    let tblGridEl = childElements(tblEl).find((c) => localName(c) === 'tblGrid');
    if (!tblGridEl) {
      const gridColsXml = Array.from({ length: colCount }, () => `<w:gridCol w:w="${colW}"/>`).join(
        '',
      );
      const gridDoc = parser.parseFromString(
        `<w:tblGrid xmlns:w="${W_NS}">${gridColsXml}</w:tblGrid>`,
        'application/xml',
      );
      if (gridDoc.documentElement) {
        const importedGrid = doc.importNode
          ? (doc.importNode(gridDoc.documentElement, true) as XmlElement)
          : gridDoc.documentElement;
        tblEl.insertBefore(importedGrid, origTrs[0]);
        tblGridEl = importedGrid;
      }
    } else {
      const existingCols = childElements(tblGridEl).filter((c) => localName(c) === 'gridCol');
      for (let c = existingCols.length; c < colCount; c++) {
        const colEl = doc.createElementNS(W_NS, 'w:gridCol');
        colEl.setAttribute('w:w', String(colW));
        tblGridEl.appendChild(colEl);
      }
    }

    const fallbackTr = origTrs[origTrs.length - 1];
    // Remove extra trailing rows if rows were deleted
    for (let r = editedRows.length; r < origTrs.length; r++) {
      tblEl.removeChild(origTrs[r]);
    }

    for (let r = 0; r < editedRows.length; r++) {
      const targetCells = editedRows[r];
      let trEl = origTrs[r];
      if (!trEl) {
        trEl = fallbackTr.cloneNode(true) as XmlElement;
        tblEl.appendChild(trEl);
      }

      const origTcs = childElements(trEl).filter((c) => localName(c) === 'tc');
      if (origTcs.length === 0) continue;
      const fallbackTc = origTcs[origTcs.length - 1];

      for (let c = 0; c < targetCells.length; c++) {
        const cellText = targetCells[c] ?? '';
        let tcEl = origTcs[c];
        if (!tcEl) {
          tcEl = fallbackTc.cloneNode(true) as XmlElement;
          trEl.appendChild(tcEl);
        }

        const pEls = childElements(tcEl).filter((ch) => localName(ch) === 'p');
        const firstP = pEls[0];
        let pPrXml = '';
        let firstRPrXml: string | undefined;
        if (firstP) {
          const pPr = childElements(firstP).find((ch) => localName(ch) === 'pPr');
          if (pPr) pPrXml = serializer.serializeToString(pPr);
          const firstR = childElements(firstP).find((ch) => localName(ch) === 'r');
          const rPr = firstR
            ? childElements(firstR).find((ch) => localName(ch) === 'rPr')
            : undefined;
          if (rPr) firstRPrXml = serializer.serializeToString(rPr);
        }

        // Replace cell paragraphs with a single styled paragraph carrying original pPr/rPr
        for (const oldP of pEls) {
          tcEl.removeChild(oldP);
        }

        const newRunsXml = renderStyledInlineToOoxml(
          cellText,
          format,
          citationMap,
          [],
          firstRPrXml,
          hasFootnotesPart,
          typographyOpts,
        );
        const newPDoc = parser.parseFromString(
          `<w:p xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">${pPrXml}${newRunsXml}</w:p>`,
          'application/xml',
        );
        if (newPDoc.documentElement) {
          const importedP = doc.importNode
            ? doc.importNode(newPDoc.documentElement, true)
            : newPDoc.documentElement;
          if (importedP) tcEl.appendChild(importedP);
        }
      }
    }

    return serializer.serializeToString(tblEl);
  } catch {
    return null;
  }
}

function buildFallbackSectPrXml(
  breakType: DocxSectionBreakType,
  bodySectPrXml: string,
): string {
  const pgSzMatch = bodySectPrXml.match(/<(?:w:)?pgSz\b[^>]*\/>/);
  const pgMarMatch = bodySectPrXml.match(/<(?:w:)?pgMar\b[^>]*\/>/);
  const colsMatch = bodySectPrXml.match(/<(?:w:)?cols\b[^>]*\/>/);
  const docGridMatch = bodySectPrXml.match(/<(?:w:)?docGrid\b[^>]*\/>/);
  const parts = [
    `<w:type w:val="${breakType}"/>`,
    pgSzMatch?.[0] ?? '',
    pgMarMatch?.[0] ?? '',
    colsMatch?.[0] ?? '',
    docGridMatch?.[0] ?? '',
  ].filter(Boolean);
  return `<w:sectPr>${parts.join('')}</w:sectPr>`;
}

function resolveSpecXml(spec?: WordParagraphStyleSpec): { pPr: string; rPr?: string } {
  if (!spec) return { pPr: '' };
  const pPr = spec.rawPPrXml || synthesizePPrXml(spec);
  const rPr = spec.rawRPrXml || synthesizeRPrXml(spec) || undefined;
  return { pPr, rPr };
}

function buildBlockXml(params: {
  block: ParsedEditBlock;
  matched?: DocxBlockStyleEntry;
  styleSidecar?: DocxStyleSidecar;
  exportTemplate?: ExportTemplate;
  sectionBreaksMap: Map<string, DocxSectionBreakEntry>;
  bodySectPrXml: string;
  overrideSectPrXml?: string;
  layoutSidecar?: DocumentLayoutSidecar;
  headingsForToc?: TocHeadingEntry[];
  onUsedToc?: () => void;
  format: EditorFormat;
  citationMap: Map<string, CitationSidecarEntry>;
  mode: 'clean' | 'redline';
  redlineBaseline?: string;
  author: string;
  nextRevId: () => number;
  nowIso: string;
  hasFootnotesPart: boolean;
  tableKey?: string;
  tablePresetMap: Map<string, TableStylePreset>;
  tablePresetOverrides?: Record<string, string>;
  onUsedTablePreset?: (preset: TableStylePreset) => void;
  isEffectiveLongQuote: boolean;
  isExcludedExplicitQuote: boolean;
  preferTemplateQuoteStyle: boolean;
  customLongQuoteStyle?: LongQuoteStyleSpec;
  onUsedCustomLongQuoteStyle?: () => void;
  semanticRole?: WordParagraphRoleKey;
  sourceRefTemplate?: DocxBlockStyleEntry;
  onPreservedSourceRef?: () => void;
  resolvedPaperLang: ResolvedPaperLanguage;
  bodyFonts: { westernFont: string; eastAsiaFont?: string };
  workTitleDecisions?: WorkTitleExportDecision[];
}): string {
  const {
    block,
    matched,
    styleSidecar,
    exportTemplate,
    sectionBreaksMap,
    bodySectPrXml,
    overrideSectPrXml,
    layoutSidecar,
    headingsForToc = [],
    onUsedToc,
    format,
    citationMap,
    mode,
    redlineBaseline,
    author,
    nextRevId,
    nowIso,
    hasFootnotesPart,
    tableKey,
    tablePresetMap,
    tablePresetOverrides,
    onUsedTablePreset,
    isEffectiveLongQuote,
    isExcludedExplicitQuote,
    preferTemplateQuoteStyle,
    customLongQuoteStyle,
    onUsedCustomLongQuoteStyle,
    semanticRole,
    sourceRefTemplate,
    onPreservedSourceRef,
    resolvedPaperLang,
    bodyFonts,
    workTitleDecisions = [],
  } = params;

  const wordTpl = exportTemplate?.kind === 'word' ? exportTemplate.word : undefined;
  const hasWordTemplate = Boolean(wordTpl);

  const quoteLang = resolveBlockQuoteLanguage(resolvedPaperLang, semanticRole);
  const isHeading = block.kind === 'heading';
  let headingWesternFont: string | undefined;
  if (isHeading && block.headingLevel && wordTpl) {
    const hRole = `h${Math.min(5, Math.max(1, block.headingLevel))}` as WordParagraphRoleKey;
    const hSpec = wordTpl.roleStyles[hRole];
    headingWesternFont = hSpec?.fontAscii || hSpec?.fontHAnsi;
  }
  const typographyOpts: RunTypographyOptions = {
    quoteLang,
    quoteWesternFont: headingWesternFont || bodyFonts.westernFont,
    quoteEastAsiaFont: bodyFonts.eastAsiaFont,
    diacriticWesternFont: isHeading
      ? headingWesternFont || bodyFonts.westernFont
      : bodyFonts.westernFont,
    preferRunWesternForQuotes: isHeading,
    preferRunWesternForDiacritics: isHeading,
  };

  if (block.kind === 'page-break') {
    if (mode === 'clean' && matched?.kind === 'page-break' && matched.rawXml) {
      return matched.rawXml;
    }
    return '<w:p><w:r><w:br w:type="page"/></w:r></w:p>';
  }

  if (block.kind === 'toc') {
    onUsedToc?.();
    const tid = block.tocId || 'toc-1';
    const tocCfg =
      layoutSidecar?.tocBlocks.find((t) => t.id === tid) ??
      createDefaultTocConfig(tid);
    const effectiveCfg = {
      ...tocCfg,
      minLevel: block.tocMinLevel ?? tocCfg.minLevel,
      maxLevel: block.tocMaxLevel ?? tocCfg.maxLevel,
    };
    return buildTocFieldXml(effectiveCfg, headingsForToc);
  }

  if (block.kind === 'section-break') {
    if (overrideSectPrXml) {
      return `<w:p><w:pPr>${overrideSectPrXml}</w:pPr></w:p>`;
    }
    const entry = block.sectionId ? sectionBreaksMap.get(block.sectionId) : undefined;
    if (entry?.sectPrXml) {
      return `<w:p><w:pPr>${entry.sectPrXml}</w:pPr></w:p>`;
    }
    if (mode === 'clean' && matched?.kind === 'section-break' && matched.rawXml) {
      return matched.rawXml;
    }
    const sectXml = buildFallbackSectPrXml(
      block.sectionBreakType ?? 'nextPage',
      bodySectPrXml,
    );
    return `<w:p><w:pPr>${sectXml}</w:pPr></w:p>`;
  }

  // 1. Display math block
  if (block.kind === 'math-block') {
    if (mode === 'clean' && !hasWordTemplate && matched && matched.originalBlockText === block.trimmed) {
      return matched.rawXml;
    }
    const pPr = matched?.pPrXml ?? '';
    return `<w:p>${pPr}${latexToOmmlXml(block.content, true)}</w:p>`;
  }

  // 2. Table block
  if (block.kind === 'table' && block.tableRows && block.tableRows.length > 0) {
    const effectiveRows =
      workTitleDecisions.length > 0
        ? block.tableRows.map((row) =>
            row.map((cell) => applyWorkTitlesToBlockText(cell, format, workTitleDecisions)),
          )
        : block.tableRows;
    const overridePresetId = tableKey ? tablePresetOverrides?.[tableKey] : undefined;
    const preserveSourceTable = overridePresetId === '__source__';
    const effectivePresetId = preserveSourceTable
      ? undefined
      : (overridePresetId || wordTpl?.defaultTablePresetId);
    const activePreset = effectivePresetId ? tablePresetMap.get(effectivePresetId) : undefined;

    if (activePreset) {
      onUsedTablePreset?.(activePreset);
      return buildStyledTableXml({
        rows: effectiveRows,
        preset: activePreset,
        renderCellInline: (cellText, defaultRPrXml) =>
          renderStyledInlineToOoxml(
            cellText,
            format,
            citationMap,
            [],
            defaultRPrXml,
            hasFootnotesPart,
            typographyOpts,
          ),
      });
    }

    if (!preserveSourceTable && hasWordTemplate && wordTpl?.tableSampleXml) {
      const tplPatched = patchOriginalTableXml(
        wordTpl.tableSampleXml,
        effectiveRows,
        format,
        citationMap,
        hasFootnotesPart,
        typographyOpts,
      );
      if (tplPatched) return tplPatched;
    }

    if ((preserveSourceTable || !hasWordTemplate) && matched?.kind === 'table') {
      if (
        mode === 'clean' &&
        matched.originalBlockText === block.trimmed &&
        matched.rawXml.includes('<w:tblPr') &&
        matched.rawXml.includes('<w:tblGrid')
      ) {
        const titledTbl =
          workTitleDecisions.length > 0
            ? applyWorkTitlesToOoxml(matched.rawXml, workTitleDecisions)
            : matched.rawXml;
        return postProcessOoxmlNodeTypography(titledTbl, {
          ...typographyOpts,
          normalizeQuotes: Boolean(quoteLang),
        });
      }
      const patched = patchOriginalTableXml(
        matched.rawXml,
        effectiveRows,
        format,
        citationMap,
        hasFootnotesPart,
        typographyOpts,
      );
      if (patched) return patched;
    }

    const colCount = Math.max(1, ...effectiveRows.map((r) => r.length));
    const colW = Math.max(800, Math.floor(9000 / colCount));
    const tblGrid = `<w:tblGrid>${`<w:gridCol w:w="${colW}"/>`.repeat(colCount)}</w:tblGrid>`;
    const tblStyleXml = wordTpl?.tableStyleId
      ? `<w:tblStyle w:val="${escapeXml(wordTpl.tableStyleId)}"/>`
      : '';
    const trs = effectiveRows
      .map(
        (row) =>
          `<w:tr>${row
            .map(
              (cell) =>
                `<w:tc><w:tcPr><w:tcBorders><w:top w:val="single" w:sz="4" w:space="0" w:color="auto"/><w:left w:val="single" w:sz="4" w:space="0" w:color="auto"/><w:bottom w:val="single" w:sz="4" w:space="0" w:color="auto"/><w:right w:val="single" w:sz="4" w:space="0" w:color="auto"/></w:tcBorders></w:tcPr><w:p>${renderStyledInlineToOoxml(cell, format, citationMap, [], undefined, hasFootnotesPart, typographyOpts)}</w:p></w:tc>`,
            )
            .join('')}</w:tr>`,
      )
      .join('');
    return `<w:tbl><w:tblPr>${tblStyleXml}<w:tblW w:w="5000" w:type="pct"/></w:tblPr>${tblGrid}${trs}</w:tbl>`;
  }

  const isKeywordBlock =
    block.kind === 'paragraph' &&
    (semanticRole === 'zhAbstractKeywords' ||
      semanticRole === 'enAbstractKeywords' ||
      detectKeywordLabelPrefix(block.content, semanticRole) !== null);

  const preserveSourceRef =
    semanticRole === 'refBody' &&
    block.kind === 'paragraph' &&
    (matched?.kind === 'paragraph' || Boolean(sourceRefTemplate));

  // 3. Verbatim lossless return for unmodified clean paragraphs/headings without review markup
  // Disabled when a custom Word ExportTemplate is active, EXCEPT preserved imported reference entries.
  if (
    (!hasWordTemplate || preserveSourceRef) &&
    !isEffectiveLongQuote &&
    !isExcludedExplicitQuote &&
    mode === 'clean' &&
    matched &&
    !matched.hasReviewMarkup &&
    matched.kind === block.kind &&
    matched.originalBlockText === block.trimmed
  ) {
    if (preserveSourceRef) onPreservedSourceRef?.();
    let xml = matched.rawXml;
    if (isKeywordBlock) {
      xml = applyKeywordPrefixBoldToOoxml(xml, semanticRole);
    }
    if (workTitleDecisions.length > 0) {
      xml = applyWorkTitlesToOoxml(xml, workTitleDecisions);
    }
    return postProcessOoxmlNodeTypography(xml, {
      ...typographyOpts,
      normalizeQuotes: Boolean(quoteLang),
    });
  }

  // 4. Resolve paragraph properties (<w:pPr>) & dominant run properties (<w:rPr>)
  let pPr = '';
  let defaultRPr: string | undefined;

  const pickTemplateRoleSpec = (
    roleStyles: NonNullable<typeof wordTpl>['roleStyles'],
    candidates: WordParagraphRoleKey[],
  ): WordParagraphStyleSpec | undefined => {
    for (const key of candidates) {
      const spec = roleStyles[key];
      if (spec) return spec;
    }
    return undefined;
  };

  if (preserveSourceRef) {
    onPreservedSourceRef?.();
    const refProto = matched?.kind === 'paragraph' ? matched : sourceRefTemplate;
    pPr = refProto?.pPrXml ?? '';
    defaultRPr = refProto?.dominantRPrXml;
  } else if (block.kind === 'paragraph' && isEffectiveLongQuote) {
    const tplQuoteSpec =
      preferTemplateQuoteStyle && wordTpl?.roleStyles.longQuote
        ? wordTpl.roleStyles.longQuote
        : undefined;
    if (tplQuoteSpec) {
      const resolved = resolveSpecXml(tplQuoteSpec);
      pPr = resolved.pPr;
      defaultRPr = resolved.rPr;
    } else if (customLongQuoteStyle) {
      pPr = synthesizeLongQuotePPrXml(customLongQuoteStyle, 'ArcLongQuote');
      defaultRPr = synthesizeLongQuoteRPrXml(customLongQuoteStyle) || undefined;
      onUsedCustomLongQuoteStyle?.();
    } else if (hasWordTemplate && wordTpl) {
      const spec = wordTpl.roleStyles.bodyIndent ?? wordTpl.roleStyles.body;
      const resolved = resolveSpecXml(spec);
      pPr = resolved.pPr;
      defaultRPr = resolved.rPr;
    }
  } else if (hasWordTemplate && wordTpl) {
    if (
      semanticRole === 'zhAbstractTitle' ||
      semanticRole === 'enAbstractTitle' ||
      semanticRole === 'refAckTitle'
    ) {
      const candidates: WordParagraphRoleKey[] =
        block.kind === 'heading' && block.headingLevel
          ? [semanticRole, `h${Math.min(5, Math.max(1, block.headingLevel))}` as WordParagraphRoleKey]
          : [semanticRole, 'bodyIndent', 'body'];
      const spec = pickTemplateRoleSpec(wordTpl.roleStyles, candidates);
      if (spec) {
        const resolved = resolveSpecXml(spec);
        pPr =
          resolved.pPr ||
          (block.kind === 'heading' && block.headingLevel
            ? `<w:pPr><w:pStyle w:val="Heading${block.headingLevel}"/></w:pPr>`
            : '');
        defaultRPr = resolved.rPr;
      } else if (block.kind === 'heading' && block.headingLevel) {
        const tpl = styleSidecar?.headingTemplates[block.headingLevel];
        pPr = tpl?.pPrXml ?? `<w:pPr><w:pStyle w:val="Heading${block.headingLevel}"/></w:pPr>`;
        defaultRPr = tpl?.rPrXml;
      }
    } else if (block.kind === 'heading' && block.headingLevel) {
      const roleKey = `h${Math.min(5, Math.max(1, block.headingLevel))}` as WordParagraphRoleKey;
      const spec = wordTpl.roleStyles[roleKey];
      if (spec) {
        const resolved = resolveSpecXml(spec);
        pPr = resolved.pPr || `<w:pPr><w:pStyle w:val="Heading${block.headingLevel}"/></w:pPr>`;
        defaultRPr = resolved.rPr;
      } else {
        const tpl = styleSidecar?.headingTemplates[block.headingLevel];
        pPr = tpl?.pPrXml ?? `<w:pPr><w:pStyle w:val="Heading${block.headingLevel}"/></w:pPr>`;
        defaultRPr = tpl?.rPrXml;
      }
    } else {
      const semanticFallback: WordParagraphRoleKey[] =
        semanticRole === 'zhAbstractKeywords'
          ? ['zhAbstractKeywords', 'zhAbstractBody', 'bodyIndent', 'body']
          : semanticRole === 'enAbstractKeywords'
            ? ['enAbstractKeywords', 'enAbstractBody', 'bodyIndent', 'body']
            : semanticRole === 'zhAbstractBody'
              ? ['zhAbstractBody', 'bodyIndent', 'body']
              : semanticRole === 'enAbstractBody'
                ? ['enAbstractBody', 'bodyIndent', 'body']
                : semanticRole === 'refBody'
                  ? ['refBody', 'body', 'bodyIndent']
                  : ['bodyIndent', 'body'];
      const spec = pickTemplateRoleSpec(wordTpl.roleStyles, semanticFallback);
      const resolved = resolveSpecXml(spec);
      pPr = resolved.pPr;
      defaultRPr = resolved.rPr;
    }
  } else if (block.kind === 'heading' && block.headingLevel) {
    if (matched?.kind === 'heading' && matched.headingLevel === block.headingLevel) {
      pPr = matched.pPrXml ?? `<w:pPr><w:pStyle w:val="Heading${block.headingLevel}"/></w:pPr>`;
      defaultRPr = matched.dominantRPrXml;
    } else {
      const tpl = styleSidecar?.headingTemplates[block.headingLevel];
      pPr = tpl?.pPrXml ?? `<w:pPr><w:pStyle w:val="Heading${block.headingLevel}"/></w:pPr>`;
      defaultRPr = tpl?.rPrXml ?? matched?.dominantRPrXml;
    }
  } else {
    if (matched?.kind === 'paragraph' && !isExcludedExplicitQuote) {
      pPr = matched.pPrXml ?? '';
      defaultRPr = matched.dominantRPrXml;
    } else if (styleSidecar?.bodyTemplate) {
      pPr = styleSidecar.bodyTemplate.pPrXml ?? '';
      defaultRPr = styleSidecar.bodyTemplate.rPrXml;
    }
  }

  // When a Word template or long-quote override is active, do not carry over source run fonts/sizes
  // EXCEPT for preserved imported reference paragraphs whose style/numbering is retained intact.
  const originalRuns =
    (hasWordTemplate && !preserveSourceRef) || isEffectiveLongQuote || isExcludedExplicitQuote
      ? []
      : (matched?.runs ?? []);

  const effectiveContent =
    workTitleDecisions.length > 0
      ? applyWorkTitlesToBlockText(block.content, format, workTitleDecisions)
      : block.content;

  // 5. Redline Track Changes Mode (<w:ins> / <w:del> with inherited <w:rPr>)
  if (mode === 'redline' && redlineBaseline !== undefined && redlineBaseline !== block.trimmed) {
    const cleanBaseRaw = redlineBaseline
      .replace(/^(#{1,6})\s+/, '')
      .replace(/^\\(?:section|subsection|subsubsection)\{(.+)\}$/s, '$1')
      .trim();
    const cleanBase = quoteLang
      ? normalizeInlineTextPreservingTokens(cleanBaseRaw, format)
      : cleanBaseRaw;
    const redlineContent = quoteLang
      ? normalizeInlineTextPreservingTokens(effectiveContent, format)
      : effectiveContent;
    const hasCjk = /[\u4e00-\u9fff]/.test(cleanBase + redlineContent);
    const parts = hasCjk
      ? diffChars(cleanBase, redlineContent)
      : diffWordsWithSpace(cleanBase, redlineContent);
    const revRuns = parts
      .map((p) => {
        if (p.added) {
          return `<w:ins w:id="${nextRevId()}" w:author="${escapeXml(author)}" w:date="${nowIso}">${emitTypographyRunsXml(p.value, defaultRPr, typographyOpts)}</w:ins>`;
        }
        if (p.removed) {
          const rPr = defaultRPr || '';
          return `<w:del w:id="${nextRevId()}" w:author="${escapeXml(author)}" w:date="${nowIso}"><w:r>${rPr}<w:delText xml:space="preserve">${escapeXml(p.value)}</w:delText></w:r></w:del>`;
        }
        return renderStyledInlineToOoxml(
          p.value,
          format,
          citationMap,
          originalRuns,
          defaultRPr,
          hasFootnotesPart,
          typographyOpts,
        );
      })
      .join('');
    const pXml = `<w:p>${pPr}${revRuns}</w:p>`;
    return isKeywordBlock ? applyKeywordPrefixBoldToOoxml(pXml, semanticRole) : pXml;
  }

  // 6. Clean reconstructed paragraph with character-level run style inheritance
  const runsXml = renderStyledInlineToOoxml(
    effectiveContent,
    format,
    citationMap,
    originalRuns,
    defaultRPr,
    hasFootnotesPart,
    typographyOpts,
  );
  const pXml = `<w:p>${pPr}${runsXml}</w:p>`;
  return isKeywordBlock ? applyKeywordPrefixBoldToOoxml(pXml, semanticRole) : pXml;
}

async function createMinimalDocxZip(title: string): Promise<JSZip> {
  const zip = new JSZip();
  zip.file(
    '[Content_Types].xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
</Types>`,
    { createFolders: false },
  );
  zip.file(
    '_rels/.rels',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>`,
    { createFolders: false },
  );
  zip.file(
    'word/_rels/document.xml.rels',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rIdStyles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>`,
    { createFolders: false },
  );
  zip.file(
    'word/styles.xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
  <w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:rPr><w:b/><w:sz w:val="32"/></w:rPr></w:style>
  <w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:rPr><w:b/><w:sz w:val="28"/></w:rPr></w:style>
  <w:style w:type="paragraph" w:styleId="Heading3"><w:name w:val="heading 3"/><w:rPr><w:b/><w:sz w:val="24"/></w:rPr></w:style>
</w:styles>`,
    { createFolders: false },
  );
  zip.file(
    'word/document.xml',
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <w:body><w:p><w:r><w:t>${escapeXml(title)}</w:t></w:r></w:p><w:sectPr/></w:body>
</w:document>`,
    { createFolders: false },
  );
  return zip;
}

function extractDocumentRootTag(origDocXml?: string): string {
  const defaultTag =
    '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">';
  if (!origDocXml) return defaultTag;
  const m = origDocXml.match(/<w:document\b[^>]*>/);
  if (!m) return defaultTag;
  let tag = m[0];
  if (!tag.includes('xmlns:w=')) {
    tag = tag.replace(
      '>',
      ' xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">',
    );
  }
  if (!tag.includes('xmlns:m=')) {
    tag = tag.replace(
      '>',
      ' xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math">',
    );
  }
  if (!tag.includes('xmlns:r=')) {
    tag = tag.replace(
      '>',
      ' xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">',
    );
  }
  return tag;
}

function extractBodySectPr(origDocXml?: string): string {
  if (!origDocXml) return '<w:sectPr/>';
  const rawChildren = sliceBodyChildXmls(origDocXml);
  for (let i = rawChildren.length - 1; i >= 0; i--) {
    if (rawChildren[i].localName === 'sectPr') {
      return rawChildren[i].rawXml;
    }
  }
  try {
    const parser = new DOMParser();
    const serializer = new XMLSerializer();
    const doc = parser.parseFromString(origDocXml, 'application/xml');
    const body = doc.documentElement
      ? childElements(doc.documentElement).find((c) => localName(c) === 'body')
      : undefined;
    if (body) {
      const sectPr = childElements(body).find((c) => localName(c) === 'sectPr');
      if (sectPr) {
        return serializer.serializeToString(sectPr);
      }
    }
  } catch {
    // Fallback below
  }
  return '<w:sectPr/>';
}

function formatOoxmlDate(): string {
  return new Date().toISOString().replace(/\.\d{3}Z$/, 'Z');
}

function computeInitialRevId(coverXmlNodes: string[], origDocXml?: string): number {
  let maxId = 99;
  const scan = (src?: string) => {
    if (!src) return;
    for (const m of src.matchAll(/\bw:id="(\d+)"/g)) {
      const val = Number(m[1]);
      if (Number.isFinite(val) && val > maxId) maxId = val;
    }
  };
  for (const node of coverXmlNodes) scan(node);
  scan(origDocXml);
  return maxId + 1;
}

function mergeDocumentRootAttrs(
  docOpenTag: string,
  extraNamespaces: Record<string, string>,
  extraIgnorable?: string,
): string {
  let tag = docOpenTag;
  for (const [attr, uri] of Object.entries(extraNamespaces)) {
    if (!new RegExp(`\\b${attr.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}=`).test(tag)) {
      tag = tag.replace(/>$/, ` ${attr}="${escapeXml(uri)}">`);
    }
  }
  if (extraIgnorable) {
    const existingM = tag.match(/\bmc:Ignorable="([^"]*)"/);
    if (existingM) {
      const mergedTokens = Array.from(
        new Set([...existingM[1].split(/\s+/), ...extraIgnorable.split(/\s+/)]),
      )
        .filter(Boolean)
        .join(' ');
      tag = tag.replace(/\bmc:Ignorable="[^"]*"/, `mc:Ignorable="${escapeXml(mergedTokens)}"`);
    } else {
      tag = tag.replace(/>$/, ` mc:Ignorable="${escapeXml(extraIgnorable)}">`);
    }
  }
  return tag;
}

/**
 * Exports edited Markdown/LaTeX back into a real .docx binary:
 * - Preserves original styles.xml, media, headers/footers, root namespaces, and untouched cover XML
 * - Supports custom Word ExportTemplate priority, cross-package cover migration, and core.xml properties
 * - Losslessly restores custom/modified paragraph styles (<w:pPr>), run fonts/bold/colors (<w:rPr>), and tables
 * - Restores Zotero/EndNote raw field XML from sidecar
 * - Supports 'redline' mode generating native Word Track Changes (<w:ins>/<w:del>)
 */
export async function exportToDocx(params: ExportDocxParams): Promise<Uint8Array> {
  const {
    baseDocxBase64,
    coverXmlNodes,
    bodyText,
    format,
    citationsSidecar,
    sectionBreaksSidecar = [],
    layoutSidecar,
    styleSidecar,
    mode,
    baselineText,
    author = 'ArcVault Author',
    title = 'ArcVault Document',
    exportTemplate,
    templateBaseDocxBase64,
    coverPolicy,
    corePropertiesOverride,
    tableStylePresets = [],
    tablePresetOverrides,
    longQuoteConfig,
    longQuoteOverrides,
    paperLanguage = 'auto',
    workTitleDecisions = [],
  } = params;

  const resolvedPaperLang = resolveEffectivePaperLanguage(paperLanguage, bodyText, format);
  const wordTemplate = exportTemplate?.kind === 'word' ? exportTemplate.word : undefined;
  const usingTemplateBase = Boolean(wordTemplate && templateBaseDocxBase64);
  const effectiveBaseB64 = usingTemplateBase ? templateBaseDocxBase64 : baseDocxBase64;

  const zip = effectiveBaseB64
    ? await JSZip.loadAsync(base64ToUint8(effectiveBaseB64))
    : await createMinimalDocxZip(title);

  if (wordTemplate && !usingTemplateBase) {
    await upsertTemplateStylesInZip(zip, wordTemplate);
  }

  // Auto-heal legacy [Content_Types].xml namespace typos stored in earlier snapshots
  const ctFile = zip.file('[Content_Types].xml');
  if (ctFile) {
    const ctXml = await ctFile.async('string');
    let fixedCt = ctXml
      .replace(
        /http:\/\/schemas\.openxmlformats\.org\/package\/2006\/contenttypes/g,
        'http://schemas.openxmlformats.org/package/2006/content-types',
      )
      .replace(
        /application\/vnd\.openxmlformats-officedocument\.relationships\+xml/g,
        'application/vnd.openxmlformats-package.relationships+xml',
      );
    if (fixedCt !== ctXml) {
      zip.file('[Content_Types].xml', fixedCt, { createFolders: false });
    }
  }

  const origDocXml = await zip.file('word/document.xml')?.async('string');
  let sectPrXml = extractBodySectPr(origDocXml);
  let docOpenTag = extractDocumentRootTag(origDocXml);
  const hasFootnotesPart = Boolean(zip.file('word/footnotes.xml'));

  // Resolve cover policy: source-cover > template-cover > none
  const effectiveCoverPolicy: ExportCoverPolicy =
    coverPolicy ??
    (coverXmlNodes.length > 0
      ? 'source-cover'
      : wordTemplate && wordTemplate.coverXmlNodes.length > 0
        ? 'template-cover'
        : 'none');

  let effectiveCoverNodes: string[] = [];
  let cachedSourceZip: JSZip | null = null;
  if (effectiveCoverPolicy === 'source-cover') {
    effectiveCoverNodes = [...coverXmlNodes];
    if (
      usingTemplateBase &&
      baseDocxBase64 &&
      templateBaseDocxBase64 !== baseDocxBase64 &&
      effectiveCoverNodes.length > 0
    ) {
      cachedSourceZip = await JSZip.loadAsync(base64ToUint8(baseDocxBase64));
      const migrated = await migrateCoverResourcesAcrossPackages(
        cachedSourceZip,
        zip,
        effectiveCoverNodes,
      );
      effectiveCoverNodes = migrated.coverXmlNodes;
      docOpenTag = mergeDocumentRootAttrs(
        docOpenTag,
        migrated.extraDocNamespaces,
        migrated.extraIgnorable,
      );
    }
  } else if (effectiveCoverPolicy === 'template-cover') {
    effectiveCoverNodes = [...(wordTemplate?.coverXmlNodes ?? [])];
  }

  const citationMap = new Map<string, CitationSidecarEntry>();
  for (const c of citationsSidecar) {
    citationMap.set(c.placeholder, c);
  }
  const sectionBreaksMap = new Map<string, DocxSectionBreakEntry>();
  for (const sb of sectionBreaksSidecar) {
    sectionBreaksMap.set(sb.id, sb);
  }

  const rawBlocks = normalizeBodyLines(bodyText);
  const parsedBlocks: ParsedEditBlock[] = [];
  for (const raw of rawBlocks) {
    const pb = classifyEditedBlock(raw, format);
    if (pb) parsedBlocks.push(pb);
  }

  const semanticRoles = resolveExportSemanticRoles(parsedBlocks);
  let effectiveStyleSidecar = styleSidecar;
  if (!effectiveStyleSidecar && baseDocxBase64 && semanticRoles.includes('refBody')) {
    try {
      const srcBundle = await parseDocxBytes(base64ToUint8(baseDocxBase64));
      effectiveStyleSidecar = extractBodyWithCoverIndex(
        srcBundle,
        srcBundle.detectedCoverEndIndex,
        format,
      ).styleSidecar;
    } catch {
      // ignore fallback parse error
    }
  }

  const alignedSidecar = effectiveStyleSidecar
    ? alignBlocksToSidecar(parsedBlocks, effectiveStyleSidecar.blocks)
    : [];

  const bodyFonts = await resolveBodyTypographyFonts(zip, wordTemplate, effectiveStyleSidecar);

  let sourceRefTemplate: DocxBlockStyleEntry | undefined;
  if (effectiveStyleSidecar?.blocks.length) {
    const srcBlockRoles = resolveExportSemanticRoles(
      effectiveStyleSidecar.blocks.map((b) => ({
        kind: b.kind === 'heading' ? 'heading' : b.kind === 'table' ? 'table' : 'paragraph',
        content: b.plainText || b.originalBlockText,
        headingLevel: b.headingLevel,
      })),
    );
    for (let k = 0; k < effectiveStyleSidecar.blocks.length; k++) {
      if (srcBlockRoles[k] !== 'refBody') continue;
      const entry = effectiveStyleSidecar.blocks[k];
      if (entry.kind !== 'paragraph') continue;
      if (!sourceRefTemplate) sourceRefTemplate = entry;
      if (/<(?:w:)?numPr\b/.test(entry.pPrXml ?? '')) {
        sourceRefTemplate = entry;
        break;
      }
    }
  }

  const ensuredLayout = ensureDocumentLayoutSidecar(layoutSidecar, bodyText);
  const useCustomLayoutSections = hasCustomizedLayoutSections(ensuredLayout);
  const headingsForToc = extractDocumentHeadingsForToc(bodyText, format, 1, 6);
  let needsUpdateFields = false;
  let needsEvenAndOdd = false;

  const sectionSectPrByBreakBlockIdx = new Map<number, string>();
  if (useCustomLayoutSections) {
    const breakBlockIndices: number[] = [];
    parsedBlocks.forEach((b, i) => {
      if (b.kind === 'section-break') breakBlockIndices.push(i);
    });
    const sectionMap = new Map(ensuredLayout.sections.map((s) => [s.id, s]));
    const orderedSections: DocumentSectionConfig[] = [
      sectionMap.get(DEFAULT_SECTION_ID) ?? createDefaultSectionConfig(DEFAULT_SECTION_ID),
    ];
    for (const bi of breakBlockIndices) {
      const sb = parsedBlocks[bi];
      const existing = sb.sectionId ? sectionMap.get(sb.sectionId) : undefined;
      if (existing) {
        orderedSections.push({
          ...existing,
          breakType: existing.breakType || sb.sectionBreakType || 'nextPage',
        });
      } else {
        orderedSections.push(
          createDefaultSectionConfig(sb.sectionId || `sec-${orderedSections.length + 1}`, {
            breakType: sb.sectionBreakType ?? 'nextPage',
          }),
        );
      }
    }

    const builtSectPrs: string[] = [];
    for (let m = 0; m < orderedSections.length; m++) {
      const sec = orderedSections[m];
      if (sec.differentOddEven) needsEvenAndOdd = true;
      const regs = await registerSectionHeaderFooterParts(zip, sec, m, m === 0, { title });
      if (regs.hasPageFields) needsUpdateFields = true;
      builtSectPrs.push(
        buildSectPrXml(
          sec,
          { headerRefs: regs.headerRefs, footerRefs: regs.footerRefs },
          m > 0,
        ),
      );
    }

    for (let k = 0; k < breakBlockIndices.length; k++) {
      sectionSectPrByBreakBlockIdx.set(breakBlockIndices[k], builtSectPrs[k]);
    }
    if (builtSectPrs.length > 0) {
      sectPrXml = builtSectPrs[builtSectPrs.length - 1];
    }
  }

  const baseBlocks: string[] = [];
  if (mode === 'redline' && baselineText !== undefined) {
    for (const raw of normalizeBodyLines(baselineText)) {
      const pb = classifyEditedBlock(raw, format);
      if (pb) baseBlocks.push(pb.trimmed);
    }
  }

  const bodyXmlParts: string[] = [];

  // Re-attach resolved cover blocks first
  if (effectiveCoverNodes.length > 0) {
    bodyXmlParts.push(...effectiveCoverNodes);
    const hasBreakAlready = effectiveCoverNodes.some(
      (x) =>
        x.includes('w:type="page"') ||
        x.includes('<w:sectPr') ||
        x.includes(':sectPr'),
    );
    const firstBodyIsBreak =
      parsedBlocks.length > 0 &&
      (parsedBlocks[0].kind === 'page-break' || parsedBlocks[0].kind === 'section-break');
    if (!hasBreakAlready && !firstBodyIsBreak) {
      const firstSection = ensuredLayout.sections.find((s) => s.id === DEFAULT_SECTION_ID);
      if (useCustomLayoutSections && firstSection?.customized) {
        bodyXmlParts.push('<w:p><w:pPr><w:sectPr><w:type w:val="nextPage"/></w:sectPr></w:pPr></w:p>');
      } else {
        bodyXmlParts.push('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
      }
    }
  }

  let revCounter = computeInitialRevId(effectiveCoverNodes, origDocXml);
  const nextRevId = () => revCounter++;
  const nowIso = formatOoxmlDate();

  const allTablePresets = getAllTableStylePresets(tableStylePresets);
  const tablePresetMap = new Map(allTablePresets.map((p) => [p.id, p]));
  const usedTablePresets = new Map<string, TableStylePreset>();

  const hasLongQuoteOverrides = Boolean(
    longQuoteOverrides && Object.keys(longQuoteOverrides).length > 0,
  );
  const effectiveLongQuoteConfig =
    longQuoteConfig ?? (hasLongQuoteOverrides ? DEFAULT_LONG_QUOTE_CONFIG : undefined);
  const longQuoteAnalysis =
    effectiveLongQuoteConfig && effectiveLongQuoteConfig.enabled
      ? analyzeLongQuotes({
          bodyText,
          format,
          config: effectiveLongQuoteConfig,
          styleSidecar,
          overrides: longQuoteOverrides,
        })
      : undefined;
  let usedCustomLongQuoteStyle = false;
  let tableCounter = 0;

  const preservedRefPartIndices: number[] = [];
  const workTitleByBlock = new Map<number, WorkTitleExportDecision[]>();
  for (const dec of workTitleDecisions) {
    const arr = workTitleByBlock.get(dec.blockIndex) ?? [];
    arr.push(dec);
    workTitleByBlock.set(dec.blockIndex, arr);
  }

  const tplRoleStyles = exportTemplate?.kind === 'word' ? exportTemplate.word?.roleStyles : undefined;
  const bodyRoleSpec = tplRoleStyles?.bodyIndent ?? tplRoleStyles?.body;
  const blankBodyPPrXml = bodyRoleSpec
    ? resolveSpecXml(bodyRoleSpec).pPr
    : (effectiveStyleSidecar?.bodyTemplate?.pPrXml ?? '');
  const blankBodyParagraphXml = `<w:p>${blankBodyPPrXml}</w:p>`;

  type ParsedBlockItem = (typeof parsedBlocks)[number];
  const isTocTitleBlock = (blk: ParsedBlockItem): boolean => {
    if (blk.kind !== 'heading' && blk.kind !== 'paragraph') return false;
    const cleaned = blk.content
      .replace(/^#{1,6}\s+/, '')
      .replace(/^\\(?:section|subsection|subsubsection)\{(.+)\}$/s, '$1')
      .replace(/[:：\s]+/g, '')
      .trim();
    return /^(?:目录|contents|tableofcontents)$/i.test(cleaned);
  };
  const isStandaloneSectionTitle = (blk: ParsedBlockItem, role?: WordParagraphRoleKey): boolean =>
    role === 'zhAbstractTitle' ||
    role === 'enAbstractTitle' ||
    role === 'refAckTitle' ||
    isTocTitleBlock(blk);
  const isBreakExportBlock = (blk: ParsedBlockItem): boolean =>
    blk.kind === 'page-break' || blk.kind === 'section-break';
  const hasTextExportBlock = (blk: ParsedBlockItem): boolean => {
    if (blk.kind === 'table') return true;
    if (blk.kind !== 'heading' && blk.kind !== 'paragraph' && blk.kind !== 'math-block') {
      return false;
    }
    return blk.content.trim().length > 0;
  };
  const isLongQuoteAt = (blockIdx: number): boolean => {
    const blk = parsedBlocks[blockIdx];
    if (!blk) return false;
    return longQuoteAnalysis
      ? longQuoteAnalysis.effectiveBlockIndices.has(blockIdx)
      : effectiveLongQuoteConfig?.enabled === false
        ? false
        : Boolean(blk.isQuote);
  };

  parsedBlocks.forEach((blk, idx) => {
    if (idx > 0) {
      const prev = parsedBlocks[idx - 1];
      const prevRole = semanticRoles[idx - 1];
      const currRole = semanticRoles[idx];
      const prevLong = isLongQuoteAt(idx - 1);
      const currLong = isLongQuoteAt(idx);
      const needsBlankLine =
        !isBreakExportBlock(prev) &&
        !isBreakExportBlock(blk) &&
        !isStandaloneSectionTitle(blk, currRole) &&
        ((isTocTitleBlock(prev) && blk.kind === 'toc') ||
          (prevRole === 'refAckTitle' && hasTextExportBlock(blk)) ||
          (blk.kind === 'heading' &&
            blk.headingLevel !== undefined &&
            blk.headingLevel >= 1 &&
            blk.headingLevel <= 5 &&
            hasTextExportBlock(prev)) ||
          (prevLong && !currLong && hasTextExportBlock(blk)) ||
          (currLong && !prevLong && hasTextExportBlock(prev)) ||
          (prevRole === 'zhAbstractBody' &&
            currRole !== 'zhAbstractBody' &&
            hasTextExportBlock(blk)) ||
          (currRole === 'zhAbstractBody' &&
            prevRole !== 'zhAbstractBody' &&
            hasTextExportBlock(prev)) ||
          (prevRole === 'enAbstractBody' &&
            currRole !== 'enAbstractBody' &&
            hasTextExportBlock(blk)) ||
          (currRole === 'enAbstractBody' &&
            prevRole !== 'enAbstractBody' &&
            hasTextExportBlock(prev)));
      if (needsBlankLine) {
        bodyXmlParts.push(blankBodyParagraphXml);
      }
    }

    const matched = alignedSidecar[idx];
    const baseBlk = mode === 'redline' ? (baseBlocks[idx] ?? '') : undefined;
    const tableKey = blk.kind === 'table' ? `tbl-${tableCounter++}` : undefined;
    const semanticRole = semanticRoles[idx];
    let didPreserveRef = false;
    const isEffectiveLongQuote = isLongQuoteAt(idx);
    const isExcludedExplicitQuote = Boolean(
      longQuoteAnalysis?.excludedExplicitBlockIndices.has(idx),
    );
    const xml = buildBlockXml({
      block: blk,
      matched,
      styleSidecar: effectiveStyleSidecar,
      exportTemplate,
      sectionBreaksMap,
      bodySectPrXml: sectPrXml,
      overrideSectPrXml: sectionSectPrByBreakBlockIdx.get(idx),
      layoutSidecar: ensuredLayout,
      headingsForToc,
      onUsedToc: () => {
        needsUpdateFields = true;
      },
      semanticRole,
      sourceRefTemplate,
      onPreservedSourceRef: () => {
        didPreserveRef = true;
      },
      format,
      citationMap,
      mode,
      redlineBaseline: baseBlk,
      author,
      nextRevId,
      nowIso,
      hasFootnotesPart,
      tableKey,
      tablePresetMap,
      tablePresetOverrides,
      onUsedTablePreset: (preset) => usedTablePresets.set(preset.id, preset),
      isEffectiveLongQuote,
      isExcludedExplicitQuote,
      preferTemplateQuoteStyle: effectiveLongQuoteConfig?.preferTemplateStyle !== false,
      customLongQuoteStyle: effectiveLongQuoteConfig?.style,
      onUsedCustomLongQuoteStyle: () => {
        usedCustomLongQuoteStyle = true;
      },
      resolvedPaperLang,
      bodyFonts,
      workTitleDecisions: workTitleByBlock.get(idx),
    });
    if (xml) {
      if (didPreserveRef) preservedRefPartIndices.push(bodyXmlParts.length);
      bodyXmlParts.push(xml);
    }
  });

  if (
    usingTemplateBase &&
    baseDocxBase64 &&
    templateBaseDocxBase64 !== baseDocxBase64 &&
    preservedRefPartIndices.length > 0
  ) {
    cachedSourceZip ??= await JSZip.loadAsync(base64ToUint8(baseDocxBase64));
    const refXmlNodes = preservedRefPartIndices.map((i) => bodyXmlParts[i]);
    const migratedRefs = await migratePackageXmlNodes(cachedSourceZip, zip, refXmlNodes, {
      stylePrefix: 'ArcRef_',
      preserveNormalStyle: true,
    });
    migratedRefs.xmlNodes.forEach((nodeXml, k) => {
      bodyXmlParts[preservedRefPartIndices[k]] = nodeXml;
    });
    docOpenTag = mergeDocumentRootAttrs(
      docOpenTag,
      migratedRefs.extraDocNamespaces,
      migratedRefs.extraIgnorable,
    );
  }

  for (const preset of usedTablePresets.values()) {
    await upsertTableStyleInZip(zip, preset);
  }
  if (usedCustomLongQuoteStyle && effectiveLongQuoteConfig?.style) {
    await upsertLongQuoteStyleInZip(zip, effectiveLongQuoteConfig.style, 'ArcLongQuote');
  }

  if (needsUpdateFields || needsEvenAndOdd) {
    await ensureSettingsXmlFlags(zip, {
      updateFields: needsUpdateFields,
      evenAndOddHeaders: needsEvenAndOdd,
    });
  }

  const newDocXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
${docOpenTag}
  <w:body>
    ${bodyXmlParts.join('\n    ')}
    ${sectPrXml}
  </w:body>
</w:document>`;

  zip.file('word/document.xml', newDocXml, { createFolders: false });

  // Write docProps/core.xml metadata (corePropertiesOverride > template.word.coreProperties > defaults)
  const mergedCoreProps: DocxCoreProperties = {
    title,
    creator: author,
    ...(wordTemplate?.coreProperties ?? {}),
    ...(corePropertiesOverride ?? {}),
  };
  await applyCorePropertiesToZip(zip, mergedCoreProps);

  return zip.generateAsync({ type: 'uint8array', compression: 'DEFLATE' });
}
