import JSZip from 'jszip';
import {
  DOMParser,
  XMLSerializer,
  type Element as XmlElement,
  type Node as XmlNode,
} from '@xmldom/xmldom';
import type {
  DocxCoreProperties,
  DocxStyleDef,
  ExportTemplate,
  LatexTemplateConfig,
  TemplateRoleKey,
  WordParagraphRoleKey,
  WordParagraphStyleSpec,
  WordTemplateConfig,
} from '../../types/archive';
import { CasObjectStore } from '../casStore';
import {
  parseCorePropertiesXml,
  parseDocxBytes,
  type ParsedBlock,
  type ParsedDocxBundle,
} from './docxParser';
import { injectLatexRequiredPackages } from './documentLayoutEngine';

export { parseCorePropertiesXml };

const W_NS = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const CP_NS = 'http://schemas.openxmlformats.org/package/2006/metadata/core-properties';
const DC_NS = 'http://purl.org/dc/elements/1.1/';
const DCTERMS_NS = 'http://purl.org/dc/terms/';
const XSI_NS = 'http://www.w3.org/2001/XMLSchema-instance';
const RELS_NS = 'http://schemas.openxmlformats.org/package/2006/relationships';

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

function formatW3cDtf(val?: string): string {
  if (!val || !val.trim()) {
    return new Date().toISOString().replace(/\.\d{3}Z$/, 'Z');
  }
  const d = new Date(val.trim());
  if (!Number.isNaN(d.getTime())) {
    return d.toISOString().replace(/\.\d{3}Z$/, 'Z');
  }
  return new Date().toISOString().replace(/\.\d{3}Z$/, 'Z');
}

export async function applyCorePropertiesToZip(
  zip: JSZip,
  props: DocxCoreProperties,
): Promise<void> {
  const existingCore = await zip.file('docProps/core.xml')?.async('string');
  const existingParsed = parseCorePropertiesXml(existingCore);
  const merged: DocxCoreProperties = {
    ...existingParsed,
    ...Object.fromEntries(
      Object.entries(props).filter(([, v]) => v !== undefined && String(v).trim() !== ''),
    ),
  };

  const created = formatW3cDtf(merged.created);
  const modified = formatW3cDtf(props.modified || new Date().toISOString());

  const parts: string[] = [];
  if (merged.title) parts.push(`  <dc:title>${escapeXml(merged.title)}</dc:title>`);
  if (merged.subject) parts.push(`  <dc:subject>${escapeXml(merged.subject)}</dc:subject>`);
  if (merged.creator) parts.push(`  <dc:creator>${escapeXml(merged.creator)}</dc:creator>`);
  if (merged.keywords) parts.push(`  <cp:keywords>${escapeXml(merged.keywords)}</cp:keywords>`);
  if (merged.description) {
    parts.push(`  <dc:description>${escapeXml(merged.description)}</dc:description>`);
  }
  if (merged.lastModifiedBy) {
    parts.push(`  <cp:lastModifiedBy>${escapeXml(merged.lastModifiedBy)}</cp:lastModifiedBy>`);
  }
  if (merged.revision) parts.push(`  <cp:revision>${escapeXml(merged.revision)}</cp:revision>`);
  if (merged.category) parts.push(`  <cp:category>${escapeXml(merged.category)}</cp:category>`);
  parts.push(`  <dcterms:created xsi:type="dcterms:W3CDTF">${escapeXml(created)}</dcterms:created>`);
  parts.push(
    `  <dcterms:modified xsi:type="dcterms:W3CDTF">${escapeXml(modified)}</dcterms:modified>`,
  );

  const coreXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<cp:coreProperties xmlns:cp="${CP_NS}" xmlns:dc="${DC_NS}" xmlns:dcterms="${DCTERMS_NS}" xmlns:dcmitype="http://purl.org/dc/dcmitype/" xmlns:xsi="${XSI_NS}">
${parts.join('\n')}
</cp:coreProperties>`;

  zip.file('docProps/core.xml', coreXml, { createFolders: false });

  // Register /docProps/core.xml in [Content_Types].xml
  const ctFile = zip.file('[Content_Types].xml');
  if (ctFile) {
    const ctXml = await ctFile.async('string');
    if (!ctXml.includes('/docProps/core.xml')) {
      const overrideTag =
        '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>';
      const updatedCt = ctXml.includes('</Types>')
        ? ctXml.replace('</Types>', `  ${overrideTag}\n</Types>`)
        : ctXml;
      zip.file('[Content_Types].xml', updatedCt, { createFolders: false });
    }
  }

  // Register metadata/core-properties in _rels/.rels
  const relsFile = zip.file('_rels/.rels');
  if (relsFile) {
    const relsXml = await relsFile.async('string');
    if (!relsXml.includes('docProps/core.xml')) {
      const usedNums = new Set<number>();
      for (const m of relsXml.matchAll(/Id="rId(\d+)"/g)) {
        usedNums.add(Number(m[1]));
      }
      let nextNum = 2;
      while (usedNums.has(nextNum)) nextNum++;
      const relTag = `<Relationship Id="rId${nextNum}" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>`;
      const updatedRels = relsXml.includes('</Relationships>')
        ? relsXml.replace('</Relationships>', `  ${relTag}\n</Relationships>`)
        : relsXml;
      zip.file('_rels/.rels', updatedRels, { createFolders: false });
    }
  } else {
    zip.file(
      '_rels/.rels',
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="${RELS_NS}">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>
</Relationships>`,
      { createFolders: false },
    );
  }
}

function parsePPrFieldsIntoSpec(pPrXml: string | undefined, spec: WordParagraphStyleSpec): void {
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
      if (ln === 'jc') {
        const val = getAttr(ch, 'val');
        if (
          val === 'left' ||
          val === 'center' ||
          val === 'right' ||
          val === 'both' ||
          val === 'distribute'
        ) {
          spec.alignment = val;
        } else if (val === 'start') {
          spec.alignment = 'left';
        } else if (val === 'end') {
          spec.alignment = 'right';
        }
      } else if (ln === 'ind') {
        const firstLine = Number(getAttr(ch, 'firstLine'));
        const firstLineChars = Number(getAttr(ch, 'firstLineChars'));
        const left = Number(getAttr(ch, 'left') || getAttr(ch, 'start'));
        const right = Number(getAttr(ch, 'right') || getAttr(ch, 'end'));
        const hanging = Number(getAttr(ch, 'hanging'));
        if (Number.isFinite(firstLine) && getAttr(ch, 'firstLine') !== '') {
          spec.firstLineIndentTwips = firstLine;
        }
        if (Number.isFinite(firstLineChars) && getAttr(ch, 'firstLineChars') !== '') {
          spec.firstLineChars = firstLineChars;
        }
        if (Number.isFinite(left) && (getAttr(ch, 'left') !== '' || getAttr(ch, 'start') !== '')) {
          spec.leftIndentTwips = left;
        }
        if (Number.isFinite(right) && (getAttr(ch, 'right') !== '' || getAttr(ch, 'end') !== '')) {
          spec.rightIndentTwips = right;
        }
        if (Number.isFinite(hanging) && getAttr(ch, 'hanging') !== '') {
          spec.hangingIndentTwips = hanging;
        }
      } else if (ln === 'spacing') {
        const before = Number(getAttr(ch, 'before'));
        const after = Number(getAttr(ch, 'after'));
        const line = Number(getAttr(ch, 'line'));
        const lineRule = getAttr(ch, 'lineRule');
        if (Number.isFinite(before) && getAttr(ch, 'before') !== '') {
          spec.spaceBeforeTwips = before;
        }
        if (Number.isFinite(after) && getAttr(ch, 'after') !== '') {
          spec.spaceAfterTwips = after;
        }
        if (Number.isFinite(line) && getAttr(ch, 'line') !== '') {
          spec.lineSpacing = line;
        }
        if (lineRule === 'auto' || lineRule === 'exact' || lineRule === 'atLeast') {
          spec.lineRule = lineRule;
        }
      } else if (ln === 'outlineLvl') {
        const lvl = Number(getAttr(ch, 'val'));
        if (Number.isInteger(lvl) && lvl >= 0 && lvl <= 9) {
          spec.outlineLvl = lvl;
        }
      }
    }
  } catch {
    // ignore malformed pPr
  }
}

function parseRPrFieldsIntoSpec(rPrXml: string | undefined, spec: WordParagraphStyleSpec): void {
  if (!rPrXml) return;
  try {
    const parser = new DOMParser();
    const wrapped = rPrXml.includes('xmlns:w=')
      ? rPrXml
      : rPrXml.replace(/^<w:rPr\b/, `<w:rPr xmlns:w="${W_NS}"`);
    const dom = parser.parseFromString(wrapped, 'application/xml');
    const root = dom.documentElement;
    if (!root) return;

    for (const ch of childElements(root)) {
      const ln = localName(ch);
      if (ln === 'rFonts') {
        const ascii = getAttr(ch, 'ascii');
        const eastAsia = getAttr(ch, 'eastAsia');
        const hAnsi = getAttr(ch, 'hAnsi');
        const cs = getAttr(ch, 'cs');
        if (ascii) spec.fontAscii = ascii;
        if (eastAsia) spec.fontEastAsia = eastAsia;
        if (hAnsi) spec.fontHAnsi = hAnsi;
        if (cs) spec.fontCs = cs;
      } else if (ln === 'sz') {
        const sz = Number(getAttr(ch, 'val'));
        if (Number.isFinite(sz) && sz > 0) spec.fontSizeHalfPt = sz;
      } else if (ln === 'b') {
        const val = getAttr(ch, 'val').toLowerCase();
        spec.bold = val !== '0' && val !== 'false';
      } else if (ln === 'i') {
        const val = getAttr(ch, 'val').toLowerCase();
        spec.italic = val !== '0' && val !== 'false';
      } else if (ln === 'color') {
        const c = getAttr(ch, 'val');
        if (c && c.toLowerCase() !== 'auto') spec.colorHex = c;
      }
    }
  } catch {
    // ignore malformed rPr
  }
}

export function resolveBlockStyleSpec(
  block: ParsedBlock,
  stylesMap: Record<string, DocxStyleDef> = {},
  docDefaultsPPrXml?: string,
  docDefaultsRPrXml?: string,
): WordParagraphStyleSpec {
  const spec: WordParagraphStyleSpec = {};
  if (docDefaultsPPrXml) parsePPrFieldsIntoSpec(docDefaultsPPrXml, spec);
  if (docDefaultsRPrXml) parseRPrFieldsIntoSpec(docDefaultsRPrXml, spec);

  // Build style inheritance chain from root ancestor -> target style
  const chain: DocxStyleDef[] = [];
  let curId = block.pStyleId;
  const visited = new Set<string>();
  for (let hop = 0; hop < 12 && curId && !visited.has(curId); hop++) {
    visited.add(curId);
    const def = stylesMap[curId];
    if (!def) break;
    chain.unshift(def);
    curId = def.basedOn;
  }

  for (const def of chain) {
    if (def.pPrXml) parsePPrFieldsIntoSpec(def.pPrXml, spec);
    if (def.rPrXml) parseRPrFieldsIntoSpec(def.rPrXml, spec);
  }

  const leafStyle = block.pStyleId ? stylesMap[block.pStyleId] : undefined;
  if (leafStyle) {
    spec.styleId = leafStyle.styleId;
    spec.styleName = leafStyle.name;
    spec.basedOn = leafStyle.basedOn;
    spec.nextStyleId = leafStyle.next;
    if (leafStyle.outlineLvl !== undefined) spec.outlineLvl = leafStyle.outlineLvl;
  } else if (block.pStyleId) {
    spec.styleId = block.pStyleId;
  }

  // Direct block overrides win over inherited style properties
  if (block.pPrXml) parsePPrFieldsIntoSpec(block.pPrXml, spec);
  if (block.dominantRPrXml) parseRPrFieldsIntoSpec(block.dominantRPrXml, spec);
  if (block.headingLevel !== undefined && spec.outlineLvl === undefined) {
    spec.outlineLvl = block.headingLevel - 1;
  }

  spec.rawPPrXml = block.pPrXml ?? leafStyle?.pPrXml;
  spec.rawRPrXml = block.dominantRPrXml ?? leafStyle?.rPrXml;

  return spec;
}

/**
 * Generates clean ECMA-376 ordered `<w:pPr>` XML from structured `WordParagraphStyleSpec`.
 */
export function synthesizePPrXml(spec: WordParagraphStyleSpec): string {
  const parts: string[] = [];
  if (spec.styleId) {
    parts.push(`<w:pStyle w:val="${escapeXml(spec.styleId)}"/>`);
  }
  if (
    spec.spaceBeforeTwips !== undefined ||
    spec.spaceAfterTwips !== undefined ||
    spec.lineSpacing !== undefined ||
    spec.lineRule !== undefined
  ) {
    const attrs: string[] = [];
    if (spec.spaceBeforeTwips !== undefined) {
      attrs.push(`w:before="${Math.round(spec.spaceBeforeTwips)}"`);
    }
    if (spec.spaceAfterTwips !== undefined) {
      attrs.push(`w:after="${Math.round(spec.spaceAfterTwips)}"`);
    }
    if (spec.lineSpacing !== undefined) {
      attrs.push(`w:line="${Math.round(spec.lineSpacing)}"`);
    }
    if (spec.lineRule) {
      attrs.push(`w:lineRule="${escapeXml(spec.lineRule)}"`);
    }
    parts.push(`<w:spacing ${attrs.join(' ')}/>`);
  }
  if (
    spec.leftIndentTwips !== undefined ||
    spec.rightIndentTwips !== undefined ||
    spec.hangingIndentTwips !== undefined ||
    spec.firstLineIndentTwips !== undefined ||
    spec.firstLineChars !== undefined
  ) {
    const attrs: string[] = [];
    if (spec.leftIndentTwips !== undefined) attrs.push(`w:left="${Math.round(spec.leftIndentTwips)}"`);
    if (spec.rightIndentTwips !== undefined) {
      attrs.push(`w:right="${Math.round(spec.rightIndentTwips)}"`);
    }
    if (spec.hangingIndentTwips !== undefined) {
      attrs.push(`w:hanging="${Math.round(spec.hangingIndentTwips)}"`);
    }
    if (spec.firstLineIndentTwips !== undefined) {
      attrs.push(`w:firstLine="${Math.round(spec.firstLineIndentTwips)}"`);
    }
    if (spec.firstLineChars !== undefined) {
      attrs.push(`w:firstLineChars="${Math.round(spec.firstLineChars)}"`);
    }
    parts.push(`<w:ind ${attrs.join(' ')}/>`);
  }
  if (spec.alignment) {
    parts.push(`<w:jc w:val="${escapeXml(spec.alignment)}"/>`);
  }
  if (spec.outlineLvl !== undefined && spec.outlineLvl >= 0 && spec.outlineLvl <= 9) {
    parts.push(`<w:outlineLvl w:val="${spec.outlineLvl}"/>`);
  }
  return parts.length > 0 ? `<w:pPr>${parts.join('')}</w:pPr>` : '';
}

/**
 * Generates clean ECMA-376 ordered `<w:rPr>` XML from structured `WordParagraphStyleSpec`.
 */
export function synthesizeRPrXml(spec: WordParagraphStyleSpec): string {
  const parts: string[] = [];
  if (spec.fontAscii || spec.fontEastAsia || spec.fontHAnsi || spec.fontCs) {
    const attrs: string[] = [];
    if (spec.fontAscii) attrs.push(`w:ascii="${escapeXml(spec.fontAscii)}"`);
    if (spec.fontEastAsia) attrs.push(`w:eastAsia="${escapeXml(spec.fontEastAsia)}"`);
    if (spec.fontHAnsi || spec.fontAscii) {
      attrs.push(`w:hAnsi="${escapeXml(spec.fontHAnsi ?? spec.fontAscii ?? '')}"`);
    }
    if (spec.fontCs) attrs.push(`w:cs="${escapeXml(spec.fontCs)}"`);
    parts.push(`<w:rFonts ${attrs.join(' ')}/>`);
  }
  if (spec.bold) parts.push('<w:b/>');
  if (spec.italic) parts.push('<w:i/>');
  if (spec.colorHex) parts.push(`<w:color w:val="${escapeXml(spec.colorHex)}"/>`);
  if (spec.fontSizeHalfPt !== undefined && spec.fontSizeHalfPt > 0) {
    parts.push(`<w:sz w:val="${Math.round(spec.fontSizeHalfPt)}"/>`);
    parts.push(`<w:szCs w:val="${Math.round(spec.fontSizeHalfPt)}"/>`);
  }
  return parts.length > 0 ? `<w:rPr>${parts.join('')}</w:rPr>` : '';
}

export interface TemplateExemplarCandidate {
  blockIndex: number;
  kind: ParsedBlock['kind'];
  previewText: string;
  headingLevel?: number;
  pStyleId?: string;
  resolvedSpec?: WordParagraphStyleSpec;
  tableStyleId?: string;
  rawXml: string;
}

export interface WordTemplateInspectionResult {
  sourceFileName: string;
  rawBytes: Uint8Array;
  bundle: ParsedDocxBundle;
  candidates: TemplateExemplarCandidate[];
  initialAssignments: Partial<Record<TemplateRoleKey, number>>;
  detectedCoverEndIndex: number;
  coverXmlNodes: string[];
  coreProperties: DocxCoreProperties;
}

function extractTableStyleIdFromXml(rawTableXml: string): string | undefined {
  const m = rawTableXml.match(/<(?:w:)?tblStyle\b[^>]*\b(?:w:)?val="([^"]+)"/);
  return m?.[1];
}

export const WORD_PARAGRAPH_ROLE_KEYS: WordParagraphRoleKey[] = [
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'body',
  'bodyIndent',
  'longQuote',
  'zhAbstractTitle',
  'zhAbstractBody',
  'zhAbstractKeywords',
  'enAbstractTitle',
  'enAbstractBody',
  'enAbstractKeywords',
  'refAckTitle',
  'refBody',
];

type AcademicSectionContext = 'none' | 'zhAbstract' | 'enAbstract' | 'ref' | 'ack';

function cleanRoleMatchText(raw: string): string {
  return raw
    .replace(/[*_`~]/g, '')
    .replace(/\s+/g, ' ')
    .trim();
}

function classifyAcademicBlockRole(
  kind: string,
  rawText: string,
  context: AcademicSectionContext,
  options: { headingLevel?: number; styleLabel?: string } = {},
): { role?: WordParagraphRoleKey; nextContext: AcademicSectionContext; handled: boolean } {
  const cleaned = cleanRoleMatchText(rawText);
  if (!cleaned) {
    if (kind === 'section-break' || kind === 'toc') {
      return { nextContext: 'none', handled: true };
    }
    return { nextContext: context, handled: false };
  }

  const compact = cleaned.replace(/\s+/g, '');
  const styleLabel = (options.styleLabel ?? '').toLowerCase();
  const normalizedHeadingCompact =
    kind === 'heading' ? compact.replace(/^(?:\d+(?:\.\d+)*|第[一二三四五六七八九十百]+[章节条])\s*/, '') : compact;

  const isShortTitleCandidate = kind === 'heading' || compact.length <= 24;
  if (isShortTitleCandidate) {
    if (
      /^(?:中文)?摘要$/.test(normalizedHeadingCompact) ||
      /摘要标题|zh.*abstract.*title|abstract.*zh.*title/.test(styleLabel)
    ) {
      return { role: 'zhAbstractTitle', nextContext: 'zhAbstract', handled: true };
    }
    if (
      /^abstract$/i.test(cleaned) ||
      /en.*abstract.*title|abstract.*en.*title/.test(styleLabel)
    ) {
      return { role: 'enAbstractTitle', nextContext: 'enAbstract', handled: true };
    }
    if (
      /^(?:目录|contents|tableofcontents|参考文献|致谢|鸣谢|谢辞|references|bibliography|acknowledg(?:e)?ments?)$/i.test(
        normalizedHeadingCompact,
      ) ||
      /toc.*heading|toc.*title|目录标题/.test(styleLabel)
    ) {
      const nextContext: AcademicSectionContext =
        /^(?:目录|contents|tableofcontents)$/i.test(normalizedHeadingCompact) ||
        /toc.*heading|toc.*title|目录标题/.test(styleLabel)
          ? 'none'
          : /^(?:致谢|鸣谢|谢辞|acknowledg)/i.test(normalizedHeadingCompact)
            ? 'ack'
            : 'ref';
      return { role: 'refAckTitle', nextContext, handled: true };
    }
  }

  if (kind === 'heading') {
    const lvl = options.headingLevel;
    const role =
      lvl && lvl >= 1 && lvl <= 5 ? (`h${lvl}` as WordParagraphRoleKey) : undefined;
    return { role, nextContext: 'none', handled: true };
  }

  if (kind === 'section-break' || kind === 'toc') {
    return { nextContext: 'none', handled: true };
  }

  if (kind === 'paragraph') {
    if (
      /^(?:[\[【]\s*)?关\s*键\s*词(?:\s*[\]】])?\s*[:：]/.test(cleaned) ||
      (context === 'zhAbstract' && /^(?:[\[【]\s*)?关\s*键\s*词/.test(compact))
    ) {
      return { role: 'zhAbstractKeywords', nextContext: 'none', handled: true };
    }
    if (
      /^(?:[\[【]\s*)?key\s*words?(?:\s*[\]】])?\s*[:：]/i.test(cleaned) ||
      (context === 'enAbstract' &&
        /^(?:[\[【]\s*)?key\s*words?(?!\s+(?:are|is|were|was|have|has|had|can|could|will|would|may|might|should|must|do|did|does)\b)\b/i.test(
          cleaned,
        ))
    ) {
      return { role: 'enAbstractKeywords', nextContext: 'none', handled: true };
    }
    if (context === 'zhAbstract' || /摘要正文|zh.*abstract.*body/.test(styleLabel)) {
      return { role: 'zhAbstractBody', nextContext: 'zhAbstract', handled: true };
    }
    if (context === 'enAbstract' || /en.*abstract.*body/.test(styleLabel)) {
      return { role: 'enAbstractBody', nextContext: 'enAbstract', handled: true };
    }
    if (
      context === 'ref' ||
      /^\[\d+\]\s+\S/.test(cleaned) ||
      /reference|bibliography|参考文献/.test(styleLabel)
    ) {
      return { role: 'refBody', nextContext: context, handled: true };
    }
  }

  return { nextContext: context, handled: false };
}

export function resolveExportSemanticRoles(
  blocks: Array<{ kind: string; content: string; headingLevel?: number }>,
): Array<WordParagraphRoleKey | undefined> {
  let sectionContext: AcademicSectionContext = 'none';
  return blocks.map((blk) => {
    const res = classifyAcademicBlockRole(blk.kind, blk.content, sectionContext, {
      headingLevel: blk.headingLevel,
    });
    sectionContext = res.nextContext;
    return res.role;
  });
}

export function autoDetectTemplateRoles(
  candidates: TemplateExemplarCandidate[],
  coverEndIndex: number,
): Partial<Record<TemplateRoleKey, number>> {
  const assignments: Partial<Record<TemplateRoleKey, number>> = {};
  const bodyPool = candidates.filter((c) => c.blockIndex >= coverEndIndex);
  const pools = bodyPool.length > 0 ? [bodyPool, candidates] : [candidates];

  for (const pool of pools) {
    let sectionContext: AcademicSectionContext = 'none';
    for (const c of pool) {
      if (c.kind === 'table' && assignments.table === undefined) {
        assignments.table = c.blockIndex;
        continue;
      }

      const styleLabel = `${c.pStyleId ?? ''} ${c.resolvedSpec?.styleName ?? ''}`;
      const semantic = classifyAcademicBlockRole(c.kind, c.previewText, sectionContext, {
        headingLevel: c.headingLevel,
        styleLabel,
      });
      sectionContext = semantic.nextContext;

      if (semantic.handled) {
        if (semantic.role && assignments[semantic.role] === undefined) {
          assignments[semantic.role] = c.blockIndex;
        }
        continue;
      }

      if (c.kind === 'paragraph' && c.previewText.trim().length > 0) {
        const lowerStyle = styleLabel.toLowerCase();
        const isQuote =
          /quote|quotation|引文|引用|摘录|blocktext/.test(lowerStyle) ||
          ((c.resolvedSpec?.leftIndentTwips ?? 0) >= 400 &&
            (c.resolvedSpec?.firstLineIndentTwips ?? 0) === 0);

        if (isQuote && assignments.longQuote === undefined) {
          assignments.longQuote = c.blockIndex;
          continue;
        }

        const hasFirstIndent =
          (c.resolvedSpec?.firstLineIndentTwips ?? 0) > 0 ||
          (c.resolvedSpec?.firstLineChars ?? 0) > 0;
        if (hasFirstIndent && assignments.bodyIndent === undefined) {
          assignments.bodyIndent = c.blockIndex;
        }
        if (assignments.body === undefined) {
          assignments.body = c.blockIndex;
        }
      }
    }
  }

  return assignments;
}

export async function inspectDocxForTemplate(
  bytes: Uint8Array,
  sourceFileName = 'template.docx',
): Promise<WordTemplateInspectionResult> {
  const bundle = await parseDocxBytes(bytes);
  const stylesMap = bundle.stylesMap ?? {};
  const candidates: TemplateExemplarCandidate[] = bundle.blocks.map((b) => {
    if (b.kind === 'table') {
      return {
        blockIndex: b.index,
        kind: b.kind,
        previewText: b.previewText,
        tableStyleId: extractTableStyleIdFromXml(b.rawXml),
        rawXml: b.rawXml,
      };
    }
    const spec =
      b.kind === 'heading' || b.kind === 'paragraph'
        ? resolveBlockStyleSpec(b, stylesMap, bundle.docDefaultsPPrXml, bundle.docDefaultsRPrXml)
        : undefined;
    return {
      blockIndex: b.index,
      kind: b.kind,
      previewText: b.previewText,
      headingLevel: b.headingLevel,
      pStyleId: b.pStyleId,
      resolvedSpec: spec,
      rawXml: b.rawXml,
    };
  });

  const coverEnd = bundle.detectedCoverEndIndex;
  const coverXmlNodes = collectCoverXmlNodes(bundle, coverEnd);
  const initialAssignments = autoDetectTemplateRoles(candidates, coverEnd);

  return {
    sourceFileName,
    rawBytes: bytes,
    bundle,
    candidates,
    initialAssignments,
    detectedCoverEndIndex: coverEnd,
    coverXmlNodes,
    coreProperties: bundle.coreProperties ?? {},
  };
}

export function collectCoverXmlNodes(
  bundle: ParsedDocxBundle,
  coverEndBlockIndex: number,
): string[] {
  const safeCutoff = Math.max(0, Math.min(bundle.blocks.length, coverEndBlockIndex));
  if (safeCutoff === 0) return [];
  if (bundle.bodyRawNodes && bundle.bodyRawNodes.length > 0) {
    const collected: string[] = [];
    for (const node of bundle.bodyRawNodes) {
      if (node.blockIndex !== undefined && node.blockIndex >= safeCutoff) {
        break;
      }
      collected.push(node.rawXml);
    }
    return collected;
  }
  return bundle.blocks.slice(0, safeCutoff).map((b) => b.rawXml);
}

export async function buildWordTemplateFromInspection(params: {
  inspection: WordTemplateInspectionResult;
  cas: CasObjectStore;
  name: string;
  description?: string;
  coverEndBlockIndex: number;
  assignments: Partial<Record<TemplateRoleKey, number>>;
  roleStyleOverrides?: Partial<Record<WordParagraphRoleKey, WordParagraphStyleSpec>>;
  defaultTablePresetId?: string;
  corePropertiesOverride?: DocxCoreProperties;
  existingId?: string;
  createdAt?: string;
}): Promise<ExportTemplate> {
  const {
    inspection,
    cas,
    name,
    description,
    coverEndBlockIndex,
    assignments,
    roleStyleOverrides = {},
    defaultTablePresetId,
    corePropertiesOverride,
    existingId,
    createdAt,
  } = params;

  const { hash } = await cas.putBytes(inspection.rawBytes);
  const candidateMap = new Map<number, TemplateExemplarCandidate>();
  for (const c of inspection.candidates) candidateMap.set(c.blockIndex, c);

  const roleStyles: Partial<Record<WordParagraphRoleKey, WordParagraphStyleSpec>> = {};
  for (const role of WORD_PARAGRAPH_ROLE_KEYS) {
    const override = roleStyleOverrides[role];
    const blockIdx = assignments[role];
    const cand = blockIdx !== undefined ? candidateMap.get(blockIdx) : undefined;
    const baseSpec = cand?.resolvedSpec;
    if (override) {
      roleStyles[role] = {
        ...(baseSpec ?? {}),
        ...override,
        rawPPrXml: synthesizePPrXml(override) || override.rawPPrXml || baseSpec?.rawPPrXml,
        rawRPrXml: synthesizeRPrXml(override) || override.rawRPrXml || baseSpec?.rawRPrXml,
      };
    } else if (baseSpec) {
      roleStyles[role] = baseSpec;
    }
  }

  const tableCand = assignments.table !== undefined ? candidateMap.get(assignments.table) : undefined;
  const coverXmlNodes = collectCoverXmlNodes(inspection.bundle, coverEndBlockIndex);
  const now = new Date().toISOString();

  return {
    id: existingId ?? `tpl_word_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
    name: name.trim() || inspection.sourceFileName.replace(/\.docx?$/i, '') || 'Word 导出模板',
    kind: 'word',
    description: description?.trim() || undefined,
    createdAt: createdAt ?? now,
    updatedAt: now,
    word: {
      baseDocxCasHash: hash,
      sourceFileName: inspection.sourceFileName,
      coverXmlNodes,
      coverEndBlockIndex,
      roleStyles,
      tableSampleXml: tableCand?.rawXml,
      tableStyleId: tableCand?.tableStyleId,
      ...(defaultTablePresetId ? { defaultTablePresetId } : {}),
      coreProperties: {
        ...inspection.coreProperties,
        ...(corePropertiesOverride ?? {}),
      },
    },
  };
}

/**
 * Ensures structured-only Word template styles exist in `word/styles.xml` when exporting
 * without a template `.docx` base package.
 */
export async function upsertTemplateStylesInZip(
  zip: JSZip,
  wordConfig: WordTemplateConfig,
): Promise<void> {
  const existingStyles = (await zip.file('word/styles.xml')?.async('string')) ??
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="${W_NS}">
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
</w:styles>`;

  const parser = new DOMParser();
  const serializer = new XMLSerializer();
  const dom = parser.parseFromString(existingStyles, 'application/xml');
  const root = dom.documentElement;
  if (!root) return;

  const existingById = new Map<string, XmlElement>();
  for (const ch of childElements(root)) {
    if (localName(ch) === 'style') {
      const sid = getAttr(ch, 'styleId');
      if (sid) existingById.set(sid, ch);
    }
  }

  const defaultIdForRole: Record<WordParagraphRoleKey, string> = {
    h1: 'Heading1',
    h2: 'Heading2',
    h3: 'Heading3',
    h4: 'Heading4',
    h5: 'Heading5',
    body: 'Normal',
    bodyIndent: 'ArcBodyIndent',
    longQuote: 'ArcLongQuote',
    zhAbstractTitle: 'ArcZhAbstractTitle',
    zhAbstractBody: 'ArcZhAbstractBody',
    zhAbstractKeywords: 'ArcZhAbstractKeywords',
    enAbstractTitle: 'ArcEnAbstractTitle',
    enAbstractBody: 'ArcEnAbstractBody',
    enAbstractKeywords: 'ArcEnAbstractKeywords',
    refAckTitle: 'ArcRefAckTitle',
    refBody: 'ArcRefBody',
  };

  for (const [roleKey, spec] of Object.entries(wordConfig.roleStyles) as Array<
    [WordParagraphRoleKey, WordParagraphStyleSpec | undefined]
  >) {
    if (!spec) continue;
    const styleId = spec.styleId || defaultIdForRole[roleKey];
    const pPrXml = spec.rawPPrXml || synthesizePPrXml(spec);
    const rPrXml = spec.rawRPrXml || synthesizeRPrXml(spec);
    const styleName = spec.styleName || styleId;

    const existingEl = existingById.get(styleId);
    if (existingEl) {
      root.removeChild(existingEl);
    }

    const basedOnXml = spec.basedOn ? `<w:basedOn w:val="${escapeXml(spec.basedOn)}"/>` : '';
    const nextXml = spec.nextStyleId ? `<w:next w:val="${escapeXml(spec.nextStyleId)}"/>` : '';
    const defaultAttr = styleId === 'Normal' ? ' w:default="1"' : '';
    const styleXml = `<w:style xmlns:w="${W_NS}" w:type="paragraph"${defaultAttr} w:styleId="${escapeXml(styleId)}"><w:name w:val="${escapeXml(styleName)}"/>${basedOnXml}${nextXml}${pPrXml}${rPrXml}</w:style>`;
    const styleDoc = parser.parseFromString(styleXml, 'application/xml');
    if (styleDoc.documentElement) {
      const imported = dom.importNode
        ? dom.importNode(styleDoc.documentElement, true)
        : styleDoc.documentElement;
      root.appendChild(imported);
      existingById.set(styleId, imported as XmlElement);
    }
  }

  zip.file('word/styles.xml', serializer.serializeToString(dom), { createFolders: false });
}

const IMAGE_CONTENT_TYPES: Record<string, string> = {
  png: 'image/png',
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  gif: 'image/gif',
  svg: 'image/svg+xml',
  bmp: 'image/bmp',
  tif: 'image/tiff',
  tiff: 'image/tiff',
  wmf: 'image/x-wmf',
  emf: 'image/x-emf',
};

function parseDocumentRootAttrs(docXml?: string): {
  namespaces: Record<string, string>;
  ignorable?: string;
} {
  const namespaces: Record<string, string> = {};
  let ignorable: string | undefined;
  if (!docXml) return { namespaces };
  const m = docXml.match(/<w:document\b([^>]*)>/);
  if (!m) return { namespaces };
  for (const attr of m[1].matchAll(/\b(xmlns(?::[A-Za-z0-9_-]+)?|mc:Ignorable)="([^"]*)"/g)) {
    if (attr[1] === 'mc:Ignorable') {
      ignorable = attr[2];
    } else {
      namespaces[attr[1]] = attr[2];
    }
  }
  return { namespaces, ignorable };
}

function collectStyleDepsFromXmlNodes(xmlNodes: string[]): Set<string> {
  const refs = new Set<string>();
  const joined = xmlNodes.join('\n');
  for (const m of joined.matchAll(/<(?:w:)?(?:pStyle|rStyle|tblStyle)\b[^>]*\b(?:w:)?val="([^"]+)"/g)) {
    refs.add(m[1]);
  }
  return refs;
}

function replaceStyleIdsInXml(xml: string, styleRemap: Map<string, string>): string {
  if (styleRemap.size === 0) return xml;
  return xml.replace(
    /(<(?:w:)?(?:pStyle|rStyle|tblStyle|basedOn|link)\b[^>]*\b(?:w:)?val=")([^"]+)(")/g,
    (_full, prefix: string, val: string, suffix: string) => {
      const next = styleRemap.get(val) ?? val;
      return `${prefix}${next}${suffix}`;
    },
  );
}

async function ensureExtensionInContentTypes(zip: JSZip, filePath: string): Promise<void> {
  const ctFile = zip.file('[Content_Types].xml');
  if (!ctFile) return;
  let ctXml = await ctFile.async('string');

  const extMatch = filePath.toLowerCase().match(/\.([a-z0-9]+)$/);
  const ext = extMatch?.[1];
  if (ext && IMAGE_CONTENT_TYPES[ext]) {
    const extRe = new RegExp(`<Default\\b[^>]*Extension="${ext}"`, 'i');
    if (!extRe.test(ctXml)) {
      ctXml = ctXml.replace(
        '</Types>',
        `  <Default Extension="${ext}" ContentType="${IMAGE_CONTENT_TYPES[ext]}"/>\n</Types>`,
      );
    }
  }

  const normPart = filePath.startsWith('/') ? filePath : `/${filePath}`;
  if (/\/header\d*\.xml$/i.test(normPart) || /\/arc_cover_.*header/i.test(normPart)) {
    if (!ctXml.includes(`PartName="${normPart}"`)) {
      ctXml = ctXml.replace(
        '</Types>',
        `  <Override PartName="${normPart}" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>\n</Types>`,
      );
    }
  } else if (/\/footer\d*\.xml$/i.test(normPart) || /\/arc_cover_.*footer/i.test(normPart)) {
    if (!ctXml.includes(`PartName="${normPart}"`)) {
      ctXml = ctXml.replace(
        '</Types>',
        `  <Override PartName="${normPart}" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>\n</Types>`,
      );
    }
  } else if (/\/theme\d*\.xml$/i.test(normPart)) {
    if (!ctXml.includes(`PartName="${normPart}"`)) {
      ctXml = ctXml.replace(
        '</Types>',
        `  <Override PartName="${normPart}" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>\n</Types>`,
      );
    }
  }

  zip.file('[Content_Types].xml', ctXml, { createFolders: false });
}

const NUM_CONTENT_TYPE =
  'application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml';
const NUM_REL_TYPE =
  'http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering';

function collectNumberingIdsFromXmlNodes(xmlNodes: string[]): Set<string> {
  const ids = new Set<string>();
  const joined = xmlNodes.join('\n');
  for (const m of joined.matchAll(/<(?:w:)?numId\b[^>]*\b(?:w:)?val="(\d+)"/g)) {
    if (m[1] !== '0') ids.add(m[1]);
  }
  return ids;
}

function replaceNumberingIdsInXml(xml: string, numIdMap: Map<string, string>): string {
  if (numIdMap.size === 0) return xml;
  return xml.replace(
    /(<(?:w:)?numId\b[^>]*\b(?:w:)?val=")(\d+)(")/g,
    (_full, prefix: string, val: string, suffix: string) =>
      `${prefix}${numIdMap.get(val) ?? val}${suffix}`,
  );
}

function injectDefaultPStyleForBareParagraphs(xml: string, styleId: string): string {
  const escaped = escapeXml(styleId);
  return xml.replace(/<w:p(\b[^>]*)>([\s\S]*?)<\/w:p>/g, (full, attrs: string, inner: string) => {
    const pPrMatch = inner.match(/^(\s*<w:pPr\b[^>]*>)([\s\S]*?)(<\/w:pPr>)/);
    if (pPrMatch) {
      if (/<(?:w:)?pStyle\b/.test(pPrMatch[2])) return full;
      const patchedInner = `${pPrMatch[1]}<w:pStyle w:val="${escaped}"/>${pPrMatch[2]}${pPrMatch[3]}${inner.slice(pPrMatch[0].length)}`;
      return `<w:p${attrs}>${patchedInner}</w:p>`;
    }
    if (/^\s*<w:pPr\s*\/>/.test(inner)) {
      const patchedInner = inner.replace(
        /^\s*<w:pPr\s*\/>/,
        `<w:pPr><w:pStyle w:val="${escaped}"/></w:pPr>`,
      );
      return `<w:p${attrs}>${patchedInner}</w:p>`;
    }
    return `<w:p${attrs}><w:pPr><w:pStyle w:val="${escaped}"/></w:pPr>${inner}</w:p>`;
  });
}

/**
 * Losslessly migrates media, relationships, header/footer fragments, theme, namespaces,
 * referenced styles, and `word/numbering.xml` definitions from `sourceZip` into `targetZip`
 * with zero rId / filename / styleId / numId collisions.
 */
export async function migratePackageXmlNodes(
  sourceZip: JSZip,
  targetZip: JSZip,
  xmlNodes: string[],
  options: { stylePrefix?: string; preserveNormalStyle?: boolean } = {},
): Promise<{
  xmlNodes: string[];
  extraDocNamespaces: Record<string, string>;
  extraIgnorable?: string;
}> {
  const stylePrefix = options.stylePrefix ?? 'ArcCover_';
  const preserveNormalStyle = Boolean(options.preserveNormalStyle);

  const srcDocXml = await sourceZip.file('word/document.xml')?.async('string');
  const { namespaces: extraDocNamespaces, ignorable: extraIgnorable } =
    parseDocumentRootAttrs(srcDocXml);

  const parser = new DOMParser();
  const serializer = new XMLSerializer();

  // 1. Collect all rIds referenced in xmlNodes using exact attribute matches
  const joinedCover = xmlNodes.join('\n');
  const referencedRIds = new Set<string>();
  for (const m of joinedCover.matchAll(/\b(?:r:(?:embed|id|link|blip))="(rId\d+)"/g)) {
    referencedRIds.add(m[1]);
  }

  const rIdMap = new Map<string, string>();
  const srcRelsStr = await sourceZip.file('word/_rels/document.xml.rels')?.async('string');
  const tgtRelsStr =
    (await targetZip.file('word/_rels/document.xml.rels')?.async('string')) ??
    `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="${RELS_NS}"></Relationships>`;

  if (srcRelsStr && referencedRIds.size > 0) {
    const srcRelsDom = parser.parseFromString(srcRelsStr, 'application/xml');
    const tgtRelsDom = parser.parseFromString(tgtRelsStr, 'application/xml');
    const tgtRoot = tgtRelsDom.documentElement;

    let maxTargetId = 0;
    const existingTargetRels = tgtRoot ? childElements(tgtRoot) : [];
    for (const rel of existingTargetRels) {
      const idAttr = rel.getAttribute('Id') || '';
      const numM = idAttr.match(/^rId(\d+)$/);
      if (numM) maxTargetId = Math.max(maxTargetId, Number(numM[1]));
    }
    const allocRId = () => `rId${++maxTargetId}`;

    const srcRelById = new Map<string, XmlElement>();
    if (srcRelsDom.documentElement) {
      for (const rel of childElements(srcRelsDom.documentElement)) {
        const id = rel.getAttribute('Id');
        if (id) srcRelById.set(id, rel);
      }
    }

    let collisionSeq = 1;
    const copiedTargetPaths = new Map<string, string>();

    const copyPartWithCollisionAvoidance = async (
      srcRelTarget: string,
      baseDir = 'word',
    ): Promise<string> => {
      const normalizedSrcPath = srcRelTarget.startsWith('word/')
        ? srcRelTarget
        : `${baseDir}/${srcRelTarget.replace(/^\/+/, '')}`;
      if (copiedTargetPaths.has(normalizedSrcPath)) {
        return copiedTargetPaths.get(normalizedSrcPath)!;
      }

      const srcEntry = sourceZip.file(normalizedSrcPath);
      if (!srcEntry) return srcRelTarget;

      let destZipPath = normalizedSrcPath;
      if (targetZip.file(destZipPath)) {
        const lastSlash = normalizedSrcPath.lastIndexOf('/');
        const dir = lastSlash >= 0 ? normalizedSrcPath.slice(0, lastSlash + 1) : '';
        const baseName = lastSlash >= 0 ? normalizedSrcPath.slice(lastSlash + 1) : normalizedSrcPath;
        destZipPath = `${dir}arc_cover_${collisionSeq++}_${baseName}`;
        while (targetZip.file(destZipPath)) {
          destZipPath = `${dir}arc_cover_${collisionSeq++}_${baseName}`;
        }
      }

      const fileBytes = await srcEntry.async('uint8array');
      targetZip.file(destZipPath, fileBytes, { createFolders: false });
      await ensureExtensionInContentTypes(targetZip, destZipPath);

      const relFromWord = destZipPath.startsWith('word/') ? destZipPath.slice(5) : destZipPath;
      copiedTargetPaths.set(normalizedSrcPath, relFromWord);

      // If this part is header/footer XML, also migrate its own _rels/<file>.rels & referenced media
      const partSlash = normalizedSrcPath.lastIndexOf('/');
      const partDir = partSlash >= 0 ? normalizedSrcPath.slice(0, partSlash) : 'word';
      const partName = partSlash >= 0 ? normalizedSrcPath.slice(partSlash + 1) : normalizedSrcPath;
      const partRelsSrcPath = `${partDir}/_rels/${partName}.rels`;
      const partRelsEntry = sourceZip.file(partRelsSrcPath);
      if (partRelsEntry) {
        const partRelsXml = await partRelsEntry.async('string');
        const partRelsDom = parser.parseFromString(partRelsXml, 'application/xml');
        if (partRelsDom.documentElement) {
          for (const pRel of childElements(partRelsDom.documentElement)) {
            if (pRel.getAttribute('TargetMode') === 'External') continue;
            const pTarget = pRel.getAttribute('Target') || '';
            if (!pTarget) continue;
            const nextSubTarget = await copyPartWithCollisionAvoidance(pTarget, partDir);
            pRel.setAttribute('Target', nextSubTarget);
          }
        }
        const destSlash = destZipPath.lastIndexOf('/');
        const destDir = destSlash >= 0 ? destZipPath.slice(0, destSlash) : 'word';
        const destName = destSlash >= 0 ? destZipPath.slice(destSlash + 1) : destZipPath;
        targetZip.file(
          `${destDir}/_rels/${destName}.rels`,
          serializer.serializeToString(partRelsDom),
          { createFolders: false },
        );
      }

      return relFromWord;
    };

    for (const oldRId of referencedRIds) {
      const srcRel = srcRelById.get(oldRId);
      if (!srcRel || !tgtRoot) continue;
      const newRId = allocRId();
      rIdMap.set(oldRId, newRId);

      const relType = srcRel.getAttribute('Type') || '';
      const relTarget = srcRel.getAttribute('Target') || '';
      const targetMode = srcRel.getAttribute('TargetMode') || '';

      let finalTarget = relTarget;
      if (targetMode !== 'External' && relTarget) {
        finalTarget = await copyPartWithCollisionAvoidance(relTarget, 'word');
      }

      const newRelEl = tgtRelsDom.createElementNS(RELS_NS, 'Relationship');
      newRelEl.setAttribute('Id', newRId);
      newRelEl.setAttribute('Type', relType);
      newRelEl.setAttribute('Target', finalTarget);
      if (targetMode) newRelEl.setAttribute('TargetMode', targetMode);
      tgtRoot.appendChild(newRelEl);
    }

    targetZip.file('word/_rels/document.xml.rels', serializer.serializeToString(tgtRelsDom), {
      createFolders: false,
    });
  }

  // Rewrite rIds only on exact attributes inside xmlNodes
  let migratedNodes = xmlNodes.map((nodeXml) => {
    if (rIdMap.size === 0) return nodeXml;
    return nodeXml.replace(
      /(\b(?:r:(?:embed|id|link|blip))=")(rId\d+)(")/g,
      (_full, prefix: string, rId: string, suffix: string) =>
        `${prefix}${rIdMap.get(rId) ?? rId}${suffix}`,
    );
  });

  // 2. Migrate referenced styles from source word/styles.xml to target word/styles.xml
  const srcStylesStr = await sourceZip.file('word/styles.xml')?.async('string');
  const styleRemap = new Map<string, string>();
  const addedStyleXmls: string[] = [];
  let tgtSDomCached: ReturnType<DOMParser['parseFromString']> | null = null;

  if (srcStylesStr) {
    const tgtStylesStr =
      (await targetZip.file('word/styles.xml')?.async('string')) ??
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="${W_NS}"></w:styles>`;

    const srcSDom = parser.parseFromString(srcStylesStr, 'application/xml');
    const tgtSDom = parser.parseFromString(tgtStylesStr, 'application/xml');
    tgtSDomCached = tgtSDom;
    const tgtRoot = tgtSDom.documentElement;

    const srcStyleEls = new Map<string, XmlElement>();
    if (srcSDom.documentElement) {
      for (const el of childElements(srcSDom.documentElement)) {
        if (localName(el) === 'style') {
          const sid = getAttr(el, 'styleId');
          if (sid) srcStyleEls.set(sid, el);
        }
      }
    }

    const tgtStyleIds = new Set<string>();
    if (tgtRoot) {
      for (const el of childElements(tgtRoot)) {
        if (localName(el) === 'style') {
          const sid = getAttr(el, 'styleId');
          if (sid) tgtStyleIds.add(sid);
        }
      }
    }

    // Collect style IDs + transitive basedOn/link dependencies
    const neededStyles = new Set<string>();
    const refsInNodes = collectStyleDepsFromXmlNodes(migratedNodes);
    if (preserveNormalStyle && srcStyleEls.has('Normal')) {
      refsInNodes.add('Normal');
    }
    const queue = Array.from(refsInNodes);
    while (queue.length > 0) {
      const sid = queue.shift()!;
      if (neededStyles.has(sid)) continue;
      neededStyles.add(sid);
      const srcEl = srcStyleEls.get(sid);
      if (!srcEl) continue;
      for (const ch of childElements(srcEl)) {
        const ln = localName(ch);
        if (ln === 'basedOn' || ln === 'link') {
          const dep = getAttr(ch, 'val');
          if (dep && !neededStyles.has(dep)) queue.push(dep);
        }
      }
    }

    for (const sid of neededStyles) {
      if ((sid === 'Normal' && !preserveNormalStyle) || !srcStyleEls.has(sid)) continue;
      if (tgtStyleIds.has(sid)) {
        let candidate = `${stylePrefix}${sid}`;
        let suffix = 2;
        while (tgtStyleIds.has(candidate)) {
          candidate = `${stylePrefix}${sid}_${suffix++}`;
        }
        styleRemap.set(sid, candidate);
        tgtStyleIds.add(candidate);
      }
    }

    for (const sid of neededStyles) {
      const srcEl = srcStyleEls.get(sid);
      if (!srcEl) continue;
      const targetId = styleRemap.get(sid) ?? sid;
      if (!styleRemap.has(sid) && tgtStyleIds.has(sid)) {
        continue;
      }
      let rawStyle = serializer.serializeToString(srcEl);
      if (targetId !== sid) {
        rawStyle = rawStyle.replace(
          new RegExp(`(\\bw:styleId=")${sid.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}(")`),
          `$1${targetId}$2`,
        );
        if (sid === 'Normal') {
          rawStyle = rawStyle.replace(/\s+\bw:default="[^"]*"/g, '');
        }
      }
      rawStyle = replaceStyleIdsInXml(rawStyle, styleRemap);
      addedStyleXmls.push(rawStyle);
    }

    migratedNodes = migratedNodes.map((n) => replaceStyleIdsInXml(n, styleRemap));
    if (preserveNormalStyle && styleRemap.has('Normal')) {
      const remappedNormal = styleRemap.get('Normal')!;
      migratedNodes = migratedNodes.map((n) =>
        injectDefaultPStyleForBareParagraphs(n, remappedNormal),
      );
    }
  }

  // 3. Migrate word/numbering.xml lists & numId references across packages without collisions
  const referencedNumIds = collectNumberingIdsFromXmlNodes([
    ...migratedNodes,
    ...addedStyleXmls,
  ]);
  const srcNumXml = await sourceZip.file('word/numbering.xml')?.async('string');
  if (referencedNumIds.size > 0 && srcNumXml) {
    const tgtNumXml =
      (await targetZip.file('word/numbering.xml')?.async('string')) ??
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:numbering xmlns:w="${W_NS}"></w:numbering>`;

    const srcNumDom = parser.parseFromString(srcNumXml, 'application/xml');
    const tgtNumDom = parser.parseFromString(tgtNumXml, 'application/xml');
    const srcNumRoot = srcNumDom.documentElement;
    const tgtNumRoot = tgtNumDom.documentElement;

    if (srcNumRoot && tgtNumRoot) {
      const srcAbstractById = new Map<string, XmlElement>();
      const srcNumById = new Map<string, XmlElement>();
      for (const el of childElements(srcNumRoot)) {
        const ln = localName(el);
        if (ln === 'abstractNum') {
          const aid = getAttr(el, 'abstractNumId');
          if (aid) srcAbstractById.set(aid, el);
        } else if (ln === 'num') {
          const nid = getAttr(el, 'numId');
          if (nid) srcNumById.set(nid, el);
        }
      }

      let maxAbsId = 0;
      let maxNumId = 0;
      let firstTgtNumEl: XmlElement | null = null;
      for (const el of childElements(tgtNumRoot)) {
        const ln = localName(el);
        if (ln === 'abstractNum') {
          const v = Number(getAttr(el, 'abstractNumId'));
          if (Number.isFinite(v)) maxAbsId = Math.max(maxAbsId, v);
        } else if (ln === 'num') {
          if (!firstTgtNumEl) firstTgtNumEl = el;
          const v = Number(getAttr(el, 'numId'));
          if (Number.isFinite(v)) maxNumId = Math.max(maxNumId, v);
        }
      }

      const absRemap = new Map<string, string>();
      const numIdMap = new Map<string, string>();
      const newAbstractXmls: string[] = [];
      const newNumXmls: string[] = [];

      for (const srcNumId of referencedNumIds) {
        const srcNumEl = srcNumById.get(srcNumId);
        if (!srcNumEl) continue;
        const absRefEl = childElements(srcNumEl).find(
          (ch) => localName(ch) === 'abstractNumId',
        );
        const srcAbsId = absRefEl ? getAttr(absRefEl, 'val') : undefined;
        let nextAbsId: string | undefined;
        if (srcAbsId && srcAbstractById.has(srcAbsId)) {
          nextAbsId = absRemap.get(srcAbsId);
          if (!nextAbsId) {
            nextAbsId = String(++maxAbsId);
            absRemap.set(srcAbsId, nextAbsId);
            let rawAbs = serializer.serializeToString(srcAbstractById.get(srcAbsId)!);
            rawAbs = rawAbs.replace(
              new RegExp(`(\\bw:abstractNumId=")${srcAbsId.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}(")`),
              `$1${nextAbsId}$2`,
            );
            rawAbs = replaceStyleIdsInXml(rawAbs, styleRemap);
            newAbstractXmls.push(rawAbs);
          }
        }

        const nextNumId = String(++maxNumId);
        numIdMap.set(srcNumId, nextNumId);
        let rawNum = serializer.serializeToString(srcNumEl);
        rawNum = rawNum.replace(
          new RegExp(`(\\bw:numId=")${srcNumId.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}(")`),
          `$1${nextNumId}$2`,
        );
        if (srcAbsId && nextAbsId) {
          rawNum = rawNum.replace(
            new RegExp(`(<(?:w:)?abstractNumId\\b[^>]*\\b(?:w:)?val=")${srcAbsId.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}(")`),
            `$1${nextAbsId}$2`,
          );
        }
        newNumXmls.push(rawNum);
      }

      for (const rawAbs of newAbstractXmls) {
        const wrapped = rawAbs.includes('xmlns:w=')
          ? rawAbs
          : rawAbs.replace(/^<w:abstractNum\b/, `<w:abstractNum xmlns:w="${W_NS}"`);
        const absDoc = parser.parseFromString(wrapped, 'application/xml');
        if (absDoc.documentElement) {
          const imported = tgtNumDom.importNode
            ? tgtNumDom.importNode(absDoc.documentElement, true)
            : absDoc.documentElement;
          if (firstTgtNumEl) {
            tgtNumRoot.insertBefore(imported, firstTgtNumEl);
          } else {
            tgtNumRoot.appendChild(imported);
          }
        }
      }

      for (const rawNum of newNumXmls) {
        const wrapped = rawNum.includes('xmlns:w=')
          ? rawNum
          : rawNum.replace(/^<w:num\b/, `<w:num xmlns:w="${W_NS}"`);
        const numDoc = parser.parseFromString(wrapped, 'application/xml');
        if (numDoc.documentElement) {
          const imported = tgtNumDom.importNode
            ? tgtNumDom.importNode(numDoc.documentElement, true)
            : numDoc.documentElement;
          tgtNumRoot.appendChild(imported);
        }
      }

      targetZip.file('word/numbering.xml', serializer.serializeToString(tgtNumDom), {
        createFolders: false,
      });

      const ctFile = targetZip.file('[Content_Types].xml');
      if (ctFile) {
        let ctXml = await ctFile.async('string');
        if (!ctXml.includes('PartName="/word/numbering.xml"')) {
          ctXml = ctXml.replace(
            '</Types>',
            `  <Override PartName="/word/numbering.xml" ContentType="${NUM_CONTENT_TYPE}"/>\n</Types>`,
          );
          targetZip.file('[Content_Types].xml', ctXml, { createFolders: false });
        }
      }

      const relsNow = await targetZip.file('word/_rels/document.xml.rels')?.async('string');
      if (relsNow && !relsNow.includes('relationships/numbering')) {
        let maxRelId = 0;
        for (const m of relsNow.matchAll(/\bId="rId(\d+)"/g)) {
          maxRelId = Math.max(maxRelId, Number(m[1]));
        }
        const numRel = `<Relationship Id="rId${maxRelId + 1}" Type="${NUM_REL_TYPE}" Target="numbering.xml"/>`;
        targetZip.file(
          'word/_rels/document.xml.rels',
          relsNow.replace('</Relationships>', `  ${numRel}\n</Relationships>`),
          { createFolders: false },
        );
      }

      migratedNodes = migratedNodes.map((n) => replaceNumberingIdsInXml(n, numIdMap));
      for (let i = 0; i < addedStyleXmls.length; i++) {
        addedStyleXmls[i] = replaceNumberingIdsInXml(addedStyleXmls[i], numIdMap);
      }
    }
  }

  // Commit migrated styles to word/styles.xml after numId rewriting
  if (tgtSDomCached?.documentElement && addedStyleXmls.length > 0) {
    const tgtRoot = tgtSDomCached.documentElement;
    for (const rawStyle of addedStyleXmls) {
      const wrapped = rawStyle.includes('xmlns:w=')
        ? rawStyle
        : rawStyle.replace(/^<w:style\b/, `<w:style xmlns:w="${W_NS}"`);
      const parsedStyleDoc = parser.parseFromString(wrapped, 'application/xml');
      if (parsedStyleDoc.documentElement) {
        const imported = tgtSDomCached.importNode
          ? tgtSDomCached.importNode(parsedStyleDoc.documentElement, true)
          : parsedStyleDoc.documentElement;
        tgtRoot.appendChild(imported);
      }
    }
    targetZip.file('word/styles.xml', serializer.serializeToString(tgtSDomCached), {
      createFolders: false,
    });
  }

  // 4. Copy theme1.xml if target lacks theme
  if (!targetZip.file('word/theme/theme1.xml') && sourceZip.file('word/theme/theme1.xml')) {
    const themeBytes = await sourceZip.file('word/theme/theme1.xml')!.async('uint8array');
    targetZip.file('word/theme/theme1.xml', themeBytes, { createFolders: false });
    await ensureExtensionInContentTypes(targetZip, 'word/theme/theme1.xml');
    const relsNow = await targetZip.file('word/_rels/document.xml.rels')?.async('string');
    if (relsNow && !relsNow.includes('theme/theme1.xml')) {
      let maxId = 0;
      for (const m of relsNow.matchAll(/Id="rId(\d+)"/g)) {
        maxId = Math.max(maxId, Number(m[1]));
      }
      const themeRel = `<Relationship Id="rId${maxId + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="theme/theme1.xml"/>`;
      targetZip.file(
        'word/_rels/document.xml.rels',
        relsNow.replace('</Relationships>', `  ${themeRel}\n</Relationships>`),
        { createFolders: false },
      );
    }
  }

  return {
    xmlNodes: migratedNodes,
    extraDocNamespaces,
    extraIgnorable,
  };
}

/**
 * Losslessly migrates media, relationships, header/footer fragments, theme, namespaces,
 * and cover-specific styles from `sourceZip` into `targetZip` with zero rId / filename / styleId collisions.
 */
export async function migrateCoverResourcesAcrossPackages(
  sourceZip: JSZip,
  targetZip: JSZip,
  coverXmlNodes: string[],
): Promise<{
  coverXmlNodes: string[];
  extraDocNamespaces: Record<string, string>;
  extraIgnorable?: string;
}> {
  const res = await migratePackageXmlNodes(sourceZip, targetZip, coverXmlNodes, {
    stylePrefix: 'ArcCover_',
    preserveNormalStyle: false,
  });
  return {
    coverXmlNodes: res.xmlNodes,
    extraDocNamespaces: res.extraDocNamespaces,
    extraIgnorable: res.extraIgnorable,
  };
}

// ============================================================================
// LaTeX Template Engine (Single .tex preamble & .zip / .cls bundle)
// ============================================================================

export const BUILTIN_LATEX_TEMPLATES: ExportTemplate[] = [
  {
    id: 'builtin_latex_ctex_thesis',
    name: '中文学术论文 (ctexart)',
    kind: 'latex',
    isBuiltin: true,
    description: '适用于中文期刊、学位论文草稿，预置 ctex、amsmath 与 booktabs 宏包。',
    createdAt: '2026-01-01T00:00:00.000Z',
    updatedAt: '2026-01-01T00:00:00.000Z',
    latex: {
      mode: 'single-tex',
      placeholderToken: '{{BODY}}',
      preambleTex: `\\documentclass[12pt,a4paper]{ctexart}
\\usepackage{amsmath,amssymb,amsthm}
\\usepackage{graphicx}
\\usepackage{booktabs}
\\usepackage{hyperref}
\\usepackage{geometry}
\\geometry{left=2.5cm,right=2.5cm,top=2.5cm,bottom=2.5cm}

\\title{{{TITLE}}}
\\author{{{AUTHOR}}}
\\date{{{DATE}}}

\\begin{document}
\\maketitle

{{BODY}}

\\end{document}
`,
    },
  },
  {
    id: 'builtin_latex_ieee_article',
    name: '标准英文论文 (article)',
    kind: 'latex',
    isBuiltin: true,
    description: 'Clean English academic article preamble with amsmath, graphicx & booktabs.',
    createdAt: '2026-01-01T00:00:00.000Z',
    updatedAt: '2026-01-01T00:00:00.000Z',
    latex: {
      mode: 'single-tex',
      placeholderToken: '{{BODY}}',
      preambleTex: `\\documentclass[11pt,a4paper]{article}
\\usepackage[utf8]{inputenc}
\\usepackage{amsmath,amssymb}
\\usepackage{graphicx}
\\usepackage{booktabs}
\\usepackage{hyperref}

\\title{{{TITLE}}}
\\author{{{AUTHOR}}}
\\date{{{DATE}}}

\\begin{document}
\\maketitle

{{BODY}}

\\end{document}
`,
    },
  },
];

function escapeLatexText(s: string): string {
  return s
    .replace(/\\/g, '\\textbackslash{}')
    .replace(/([&%$#_{}])/g, '\\$1');
}

export function renderLatexWithSingleTemplate(
  preambleTex: string,
  bodyTex: string,
  meta: { title?: string; author?: string; date?: string } = {},
  placeholderToken = '{{BODY}}',
  requiredPackages: string[] = [],
): string {
  let out = preambleTex;
  const title = escapeLatexText(meta.title?.trim() || 'Untitled Document');
  const author = escapeLatexText(meta.author?.trim() || 'ArcVault Author');
  const date = escapeLatexText(meta.date?.trim() || '\\today').replace('\\textbackslash{}today', '\\today');

  out = out
    .replace(/\{\{TITLE\}\}/g, title)
    .replace(/\{\{AUTHOR\}\}/g, author)
    .replace(/\{\{DATE\}\}/g, date);

  const customToken = placeholderToken.trim() || '{{BODY}}';
  const candidateTokens = Array.from(
    new Set([customToken, '{{BODY}}', '% ARCVAULT_BODY', '%%BODY%%']),
  );

  let rendered: string;
  const matchedTok = candidateTokens.find((tok) => out.includes(tok));
  if (matchedTok) {
    rendered = out.replaceAll(matchedTok, bodyTex);
  } else if (/\\end\{document\}/.test(out)) {
    rendered = out.replace(/\\end\{document\}/, `${bodyTex}\n\n\\end{document}`);
  } else if (/\\begin\{document\}/.test(out)) {
    rendered = `${out.trimEnd()}\n\n${bodyTex}\n\n\\end{document}\n`;
  } else {
    rendered = `${out.trimEnd()}\n\n\\begin{document}\n\n${bodyTex}\n\n\\end{document}\n`;
  }
  return injectLatexRequiredPackages(rendered, requiredPackages);
}

export interface LatexZipInspectionResult {
  sourceFileName: string;
  rawBytes: Uint8Array;
  texFiles: string[];
  texFileContents: Record<string, string>;
  clsFiles: string[];
  entryTexPath: string;
  entryTexContent: string;
}

export async function inspectLatexZipTemplate(
  bytes: Uint8Array,
  sourceFileName = 'latex_template.zip',
): Promise<LatexZipInspectionResult> {
  const zip = await JSZip.loadAsync(bytes);
  const texFiles: string[] = [];
  const clsFiles: string[] = [];
  const texFileContents: Record<string, string> = {};

  zip.forEach((relPath, entry) => {
    if (entry.dir) return;
    if (/\.tex$/i.test(relPath)) texFiles.push(relPath);
    if (/\.(cls|sty|bst)$/i.test(relPath)) clsFiles.push(relPath);
  });

  if (texFiles.length === 0) {
    throw new Error('压缩包中未找到任何 .tex 主入口文件');
  }

  texFiles.sort((a, b) => {
    const aDepth = a.split('/').length;
    const bDepth = b.split('/').length;
    if (aDepth !== bDepth) return aDepth - bDepth;
    return a.localeCompare(b);
  });

  for (const tf of texFiles) {
    texFileContents[tf] = (await zip.file(tf)?.async('string')) ?? '';
  }

  let entryTexPath = texFiles[0];
  let entryTexContent = texFileContents[entryTexPath] ?? '';

  for (const candidate of texFiles) {
    const content = texFileContents[candidate] ?? '';
    const hasDocClass = /\\documentclass(?:\[[^\]]*\])?\{[^}]+\}/.test(content);
    const hasBeginDoc = /\\begin\{document\}/.test(content);
    if (hasDocClass && hasBeginDoc) {
      entryTexPath = candidate;
      entryTexContent = content;
      break;
    }
  }

  return {
    sourceFileName,
    rawBytes: bytes,
    texFiles,
    texFileContents,
    clsFiles: clsFiles.sort(),
    entryTexPath,
    entryTexContent,
  };
}

export async function buildLatexZipTemplateFromInspection(params: {
  inspection: LatexZipInspectionResult;
  cas: CasObjectStore;
  name: string;
  description?: string;
  entryTexPath: string;
  preambleTex: string;
  placeholderToken?: string;
  existingId?: string;
  createdAt?: string;
}): Promise<ExportTemplate> {
  const { hash } = await params.cas.putBytes(params.inspection.rawBytes);
  const now = new Date().toISOString();
  return {
    id: params.existingId ?? `tpl_tex_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
    name:
      params.name.trim() ||
      params.inspection.sourceFileName.replace(/\.(zip|tex)$/i, '') ||
      'LaTeX 整包模板',
    kind: 'latex',
    description: params.description?.trim() || undefined,
    createdAt: params.createdAt ?? now,
    updatedAt: now,
    latex: {
      mode: 'zip-bundle',
      sourceFileName: params.inspection.sourceFileName,
      entryTexPath: params.entryTexPath,
      preambleTex: params.preambleTex,
      placeholderToken: params.placeholderToken?.trim() || '{{BODY}}',
      bundleZipCasHash: hash,
      clsFiles: params.inspection.clsFiles,
    },
  };
}

export async function exportLatexZipBundle(params: {
  zipBytes: Uint8Array;
  entryTexPath: string;
  bodyTex: string;
  meta?: { title?: string; author?: string; date?: string };
  placeholderToken?: string;
  overrideEntryTex?: string;
  requiredPackages?: string[];
}): Promise<Uint8Array> {
  const zip = await JSZip.loadAsync(params.zipBytes);
  const rawEntry =
    params.overrideEntryTex ??
    (await zip.file(params.entryTexPath)?.async('string')) ??
    '\\documentclass{article}\n\\begin{document}\n{{BODY}}\n\\end{document}\n';

  const renderedEntry = renderLatexWithSingleTemplate(
    rawEntry,
    params.bodyTex,
    params.meta,
    params.placeholderToken,
    params.requiredPackages,
  );
  zip.file(params.entryTexPath, renderedEntry, { createFolders: false });
  return zip.generateAsync({ type: 'uint8array', compression: 'DEFLATE' });
}

export function getEffectiveLatexConfig(tpl?: ExportTemplate): LatexTemplateConfig | undefined {
  return tpl?.kind === 'latex' ? tpl.latex : undefined;
}

export const TEMPLATE_BACKUP_FORMAT = 'arcvault-template-backup';
export const TEMPLATE_BACKUP_VERSION = 1;

export interface TemplateBackupPayload {
  format: typeof TEMPLATE_BACKUP_FORMAT;
  version: number;
  exportedAt: string;
  templates: ExportTemplate[];
  casObjects: Record<string, string>;
}

/**
 * Serializes one or more ExportTemplates together with any referenced CAS binary
 * blobs (Word base .docx or LaTeX .zip bundles) into a self-contained JSON string.
 */
export function serializeTemplateBackup(
  templates: ExportTemplate[],
  cas: CasObjectStore,
): string {
  const casObjects: Record<string, string> = {};
  for (const tpl of templates) {
    const wordHash = tpl.word?.baseDocxCasHash;
    if (wordHash) {
      const blob = cas.getText(wordHash);
      if (blob !== undefined) casObjects[wordHash] = blob;
    }
    const latexHash = tpl.latex?.bundleZipCasHash;
    if (latexHash) {
      const blob = cas.getText(latexHash);
      if (blob !== undefined) casObjects[latexHash] = blob;
    }
  }
  const payload: TemplateBackupPayload = {
    format: TEMPLATE_BACKUP_FORMAT,
    version: TEMPLATE_BACKUP_VERSION,
    exportedAt: new Date().toISOString(),
    templates: templates.map((t) => ({ ...t, isBuiltin: false })),
    casObjects,
  };
  return JSON.stringify(payload, null, 2);
}

function isValidExportTemplateCandidate(raw: unknown): raw is ExportTemplate {
  if (!raw || typeof raw !== 'object') return false;
  const obj = raw as Record<string, unknown>;
  if (typeof obj.name !== 'string' || !obj.name.trim()) return false;
  if (obj.kind !== 'word' && obj.kind !== 'latex') return false;
  if (obj.kind === 'word' && (!obj.word || typeof obj.word !== 'object')) return false;
  if (obj.kind === 'latex' && (!obj.latex || typeof obj.latex !== 'object')) return false;
  return true;
}

/**
 * Parses a shared template backup JSON file (supports dedicated template backups,
 * full workspace backups containing `exportTemplates`, or a single ExportTemplate JSON).
 */
export function parseTemplateBackup(raw: string): {
  templates: ExportTemplate[];
  casObjects: Record<string, string>;
} | null {
  if (!raw || typeof raw !== 'string') return null;
  try {
    const parsed = JSON.parse(raw) as Record<string, unknown> | null;
    if (!parsed || typeof parsed !== 'object') return null;

    let rawTemplates: unknown[] = [];
    if (Array.isArray(parsed.templates)) {
      rawTemplates = parsed.templates;
    } else if (Array.isArray(parsed.exportTemplates)) {
      rawTemplates = parsed.exportTemplates;
    } else if (isValidExportTemplateCandidate(parsed)) {
      rawTemplates = [parsed];
    } else {
      return null;
    }

    const now = new Date().toISOString();
    const templates: ExportTemplate[] = [];
    for (const item of rawTemplates) {
      if (!isValidExportTemplateCandidate(item)) continue;
      templates.push({
        ...item,
        id: typeof item.id === 'string' && item.id.trim()
          ? item.id.trim()
          : `tpl_imp_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
        isBuiltin: false,
        createdAt: typeof item.createdAt === 'string' && item.createdAt ? item.createdAt : now,
        updatedAt: typeof item.updatedAt === 'string' && item.updatedAt ? item.updatedAt : now,
      });
    }
    if (templates.length === 0) return null;

    const casObjects: Record<string, string> = {};
    if (parsed.casObjects && typeof parsed.casObjects === 'object' && !Array.isArray(parsed.casObjects)) {
      for (const [k, v] of Object.entries(parsed.casObjects as Record<string, unknown>)) {
        if (typeof v === 'string') {
          casObjects[k] = v;
        }
      }
    }

    return { templates, casObjects };
  } catch {
    return null;
  }
}
