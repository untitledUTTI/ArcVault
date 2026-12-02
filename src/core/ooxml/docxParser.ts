import JSZip from 'jszip';
import {
  DOMParser,
  XMLSerializer,
  type Element as XmlElement,
  type Node as XmlNode,
} from '@xmldom/xmldom';
import { ommlNodeToLatex } from './ommlToLatex';
import type {
  AnnotationItem,
  CitationSidecarEntry,
  DocumentLayoutSidecar,
  DocumentSectionConfig,
  DocumentTocConfig,
  DocxBlockStyleEntry,
  DocxCoreProperties,
  DocxSectionBreakEntry,
  DocxSectionBreakType,
  DocxStyleDef,
  DocxStyleSidecar,
  DocxStyledRun,
  EditorFormat,
  MediaAsset,
} from '../../types/archive';
import {
  createDefaultTocConfig,
  DEFAULT_SECTION_ID,
  parseSectPrToSectionConfig,
} from './documentLayoutEngine';
import {
  coalesceParagraphTokens,
  stitchParagraphTokenBlocks,
  type ParaMarkRevision,
  type ParagraphToken,
} from './revisionCoalescer';

export interface ParsedSegment {
  text: string;
  commentIds: string[];
  revisionId?: string;
  rPrXml?: string;
}

export interface ParsedBlock {
  index: number;
  kind: 'heading' | 'paragraph' | 'table' | 'math-block' | 'page-break' | 'section-break' | 'toc' | 'sdt-cover' | 'raw-xml';
  headingLevel?: number;
  pStyleId?: string;
  pPrXml?: string;
  dominantRPrXml?: string;
  hasReviewMarkup?: boolean;
  previewText: string;
  rawXml: string;
  bodyRawXml?: string;
  hasExplicitBreakAfter: boolean;
  hasPageBreakBefore?: boolean;
  hasPageBreakAfter?: boolean;
  sectionBreakXml?: string;
  sectionBreakType?: DocxSectionBreakType;
  tocMinLevel?: number;
  tocMaxLevel?: number;
  tocShowPageNumbers?: boolean;
  tocHyperlinks?: boolean;
  isCoverSdt: boolean;
  segments: ParsedSegment[];
  tableRows?: string[][];
}

export interface BodyRawNode {
  localName: string;
  rawXml: string;
  blockIndex?: number;
}

export interface CommentMeta {
  id: string;
  author: string;
  date: string;
  text: string;
}

export interface RevisionMeta {
  id: string;
  kind: 'delete' | 'insert' | 'replace';
  author: string;
  date: string;
  originalText: string;
  suggestedText: string;
}

export interface ParsedDocxBundle {
  rawBytes: Uint8Array;
  blocks: ParsedBlock[];
  bodyRawNodes?: BodyRawNode[];
  detectedCoverEndIndex: number;
  commentsMap: Record<string, CommentMeta>;
  revisionsMap: Record<string, RevisionMeta>;
  footnotesMap: Record<string, string>;
  citationsSidecar: CitationSidecarEntry[];
  sectionBreaksSidecar?: DocxSectionBreakEntry[];
  mediaAssets: Record<string, MediaAsset>;
  stylesMap?: Record<string, DocxStyleDef>;
  styleRPrMap?: Record<string, string>;
  docDefaultsPPrXml?: string;
  docDefaultsRPrXml?: string;
  coreProperties?: DocxCoreProperties;
  headerTextByRId?: Record<string, string>;
  footerTextByRId?: Record<string, string>;
  evenAndOddHeaders?: boolean;
  bodySectPrXml?: string;
}

export interface ExtractedDocContent {
  format: EditorFormat;
  text: string;
  annotations: AnnotationItem[];
  coverXmlNodes: string[];
  coverBlockCount: number;
  citationsSidecar: CitationSidecarEntry[];
  sectionBreaksSidecar: DocxSectionBreakEntry[];
  layoutSidecar?: DocumentLayoutSidecar;
  styleSidecar?: DocxStyleSidecar;
  mediaAssets: Record<string, MediaAsset>;
  coreProperties?: DocxCoreProperties;
}

export const INSERTION_ANCHOR_TOKEN = '⟨待插入⟩';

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

function findDescendant(node: XmlNode, targetLocal: string): XmlElement | undefined {
  for (let i = 0; i < node.childNodes.length; i++) {
    const ch = node.childNodes[i];
    if (ch.nodeType === 1) {
      if (localName(ch) === targetLocal) return ch as XmlElement;
      const nested = findDescendant(ch, targetLocal);
      if (nested) return nested;
    }
  }
  return undefined;
}

function findDescendants(node: XmlNode, targetLocal: string): XmlElement[] {
  const out: XmlElement[] = [];
  for (let i = 0; i < node.childNodes.length; i++) {
    const ch = node.childNodes[i];
    if (ch.nodeType === 1) {
      if (localName(ch) === targetLocal) out.push(ch as XmlElement);
      out.push(...findDescendants(ch, targetLocal));
    }
  }
  return out;
}

export function uint8ToBase64(bytes: Uint8Array): string {
  let bin = '';
  const chunkSize = 0x8000;
  for (let i = 0; i < bytes.length; i += chunkSize) {
    bin += String.fromCharCode(...bytes.subarray(i, i + chunkSize));
  }
  return btoa(bin);
}

export function base64ToUint8(b64: string): Uint8Array {
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) {
    bytes[i] = bin.charCodeAt(i);
  }
  return bytes;
}

function mimeFromExt(name: string): string {
  const lower = name.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.svg')) return 'image/svg+xml';
  if (lower.endsWith('.gif')) return 'image/gif';
  return 'application/octet-stream';
}

function matchHeadingNameOrId(val: string): number | undefined {
  const clean = val.trim();
  if (!clean) return undefined;
  const match =
    clean.match(/^(?:Heading|标题|H)\s*([1-6])$/i) ||
    clean.match(/^([1-6])$/);
  if (match) return Number(match[1]);
  if (/^Title$/i.test(clean)) return 1;
  return undefined;
}

function detectHeadingLevel(
  pEl: XmlElement,
  stylesMap: Record<string, DocxStyleDef> = {},
): number | undefined {
  const pPr = childElements(pEl).find((c) => localName(c) === 'pPr');
  if (!pPr) return undefined;

  // 1. Direct w:outlineLvl on paragraph
  const directOutline = childElements(pPr).find((c) => localName(c) === 'outlineLvl');
  if (directOutline) {
    const rawLvl = Number(getAttr(directOutline, 'val'));
    if (Number.isInteger(rawLvl) && rawLvl >= 0 && rawLvl <= 5) {
      return rawLvl + 1;
    }
  }

  // 2. Paragraph style ID & styles.xml inheritance chain
  const pStyle = childElements(pPr).find((c) => localName(c) === 'pStyle');
  const styleVal = getAttr(pStyle, 'val');
  if (!styleVal) return undefined;

  const directMatch = matchHeadingNameOrId(styleVal);
  if (directMatch) return directMatch;

  let curId: string | undefined = styleVal;
  const visited = new Set<string>();
  for (let hop = 0; hop < 8 && curId && !visited.has(curId); hop++) {
    visited.add(curId);
    const def: DocxStyleDef | undefined = stylesMap[curId];
    if (!def) break;
    if (
      typeof def.outlineLvl === 'number' &&
      def.outlineLvl >= 0 &&
      def.outlineLvl <= 5
    ) {
      return def.outlineLvl + 1;
    }
    const byName = matchHeadingNameOrId(def.name) ?? matchHeadingNameOrId(def.styleId);
    if (byName) return byName;
    curId = def.basedOn;
  }

  return undefined;
}

export function parseCorePropertiesXml(coreXmlStr: string | undefined): DocxCoreProperties {
  if (!coreXmlStr || !coreXmlStr.trim()) return {};
  try {
    const parser = new DOMParser();
    const dom = parser.parseFromString(coreXmlStr, 'application/xml');
    const out: DocxCoreProperties = {};
    const all = dom.getElementsByTagName('*');
    for (let i = 0; i < all.length; i++) {
      const el = all[i];
      const ln = localName(el);
      const val = (el.textContent ?? '').trim();
      if (!val) continue;
      if (ln === 'title') out.title = val;
      else if (ln === 'subject') out.subject = val;
      else if (ln === 'creator') out.creator = val;
      else if (ln === 'keywords') out.keywords = val;
      else if (ln === 'description') out.description = val;
      else if (ln === 'lastModifiedBy') out.lastModifiedBy = val;
      else if (ln === 'revision') out.revision = val;
      else if (ln === 'category') out.category = val;
      else if (ln === 'created') out.created = val;
      else if (ln === 'modified') out.modified = val;
    }
    return out;
  } catch {
    return {};
  }
}

function parseStylesXml(
  stylesXmlStr: string | undefined,
  parser: DOMParser,
  serializer: XMLSerializer,
): {
  stylesMap: Record<string, DocxStyleDef>;
  styleRPrMap: Record<string, string>;
  docDefaultsPPrXml?: string;
  docDefaultsRPrXml?: string;
} {
  const stylesMap: Record<string, DocxStyleDef> = {};
  const styleRPrMap: Record<string, string> = {};
  let docDefaultsPPrXml: string | undefined;
  let docDefaultsRPrXml: string | undefined;
  if (!stylesXmlStr) return { stylesMap, styleRPrMap };

  const sDom = parser.parseFromString(stylesXmlStr, 'application/xml');
  const nodes = sDom.getElementsByTagName('*');
  for (let i = 0; i < nodes.length; i++) {
    const el = nodes[i];
    const ln = localName(el);
    if (ln === 'docDefaults') {
      const pPrDefault = childElements(el).find((c) => localName(c) === 'pPrDefault');
      const rPrDefault = childElements(el).find((c) => localName(c) === 'rPrDefault');
      const defPPr = pPrDefault
        ? childElements(pPrDefault).find((c) => localName(c) === 'pPr')
        : undefined;
      const defRPr = rPrDefault
        ? childElements(rPrDefault).find((c) => localName(c) === 'rPr')
        : undefined;
      if (defPPr) docDefaultsPPrXml = serializer.serializeToString(defPPr);
      if (defRPr) docDefaultsRPrXml = serializer.serializeToString(defRPr);
      continue;
    }
    if (ln !== 'style') continue;
    const styleId = getAttr(el, 'styleId');
    if (!styleId) continue;

    const rawType = getAttr(el, 'type');
    const type: DocxStyleDef['type'] =
      rawType === 'character' || rawType === 'table' || rawType === 'numbering'
        ? rawType
        : 'paragraph';
    const isDefault = getAttr(el, 'default') === '1' || getAttr(el, 'default') === 'true';

    const children = childElements(el);
    const nameEl = children.find((c) => localName(c) === 'name');
    const basedOnEl = children.find((c) => localName(c) === 'basedOn');
    const nextEl = children.find((c) => localName(c) === 'next');
    const pPrEl = children.find((c) => localName(c) === 'pPr');
    const rPrEl = children.find((c) => localName(c) === 'rPr');
    const outlineEl = pPrEl
      ? childElements(pPrEl).find((c) => localName(c) === 'outlineLvl')
      : undefined;
    const outlineNum = outlineEl ? Number(getAttr(outlineEl, 'val')) : NaN;
    const pPrXml = pPrEl ? serializer.serializeToString(pPrEl) : undefined;
    const rPrXml = rPrEl ? serializer.serializeToString(rPrEl) : undefined;

    stylesMap[styleId] = {
      styleId,
      name: getAttr(nameEl, 'val') || styleId,
      type,
      basedOn: getAttr(basedOnEl, 'val') || undefined,
      next: getAttr(nextEl, 'val') || undefined,
      outlineLvl:
        Number.isInteger(outlineNum) && outlineNum >= 0 && outlineNum <= 9
          ? outlineNum
          : undefined,
      isDefault,
      pPrXml,
      rPrXml,
    };

    if (rPrXml) {
      styleRPrMap[styleId] = rPrXml;
    }
  }

  return { stylesMap, styleRPrMap, docDefaultsPPrXml, docDefaultsRPrXml };
}

function isZhAbstractHeadingText(text: string): boolean {
  const compact = text.replace(/[\s\u3000]+/g, '').trim();
  if (!compact || compact.length > 24) return false;
  return /^[\[\【]?(?:中文|论文|内容)?摘要[\]\】]?[：:]?$/.test(compact);
}

function isBodyStartText(text: string): boolean {
  const t = text.trim();
  return (
    /^(摘要|Abstract|摘\s*要|目\s*录|引言|绪论|第[一二三四五六七八九十1-9]+章|1[\.\s、])/.test(t)
  );
}

function isFrontMatterDeclarationText(text: string): boolean {
  const t = text.trim();
  return /^(原创性声明|独创性声明|学位论文原创性声明|版权使用授权书|学位论文版权使用授权书|关于论文使用授权|授权声明|版权声明|Statement of Originality|Thesis Declaration)/i.test(
    t,
  );
}

function parseTocInstrOptions(instr: string): {
  minLevel: number;
  maxLevel: number;
  showPageNumbers: boolean;
  hyperlinks: boolean;
} {
  const lvlM = instr.match(/\\o\s+"(\d)-(\d)"/i);
  const minLevel = lvlM ? Math.min(6, Math.max(1, Number(lvlM[1]))) : 1;
  const maxLevel = lvlM ? Math.min(6, Math.max(minLevel, Number(lvlM[2]))) : 3;
  const showPageNumbers = !/\\n\b/i.test(instr);
  const hyperlinks = /\\h\b/i.test(instr);
  return { minLevel, maxLevel, showPageNumbers, hyperlinks };
}

function parseTocStyleLevel(
  styleId: string | undefined,
  stylesMap: Record<string, DocxStyleDef>,
): number | undefined {
  if (!styleId) return undefined;
  const m1 = styleId.trim().match(/^TOC\s*([1-9])$/i);
  if (m1) return Number(m1[1]);
  const sName = stylesMap[styleId]?.name?.trim() ?? '';
  const m2 = sName.match(/^toc\s*([1-9])$/i);
  return m2 ? Number(m2[1]) : undefined;
}

function isTocParagraphStyle(
  styleId: string | undefined,
  stylesMap: Record<string, DocxStyleDef>,
): boolean {
  return parseTocStyleLevel(styleId, stylesMap) !== undefined;
}

function isTocHeadingStyle(
  styleId: string | undefined,
  stylesMap: Record<string, DocxStyleDef>,
): boolean {
  if (!styleId) return false;
  if (/^TOC\s*Heading$/i.test(styleId.trim())) return true;
  const sName = stylesMap[styleId]?.name?.trim() ?? '';
  return /^toc\s*heading$/i.test(sName);
}

function extractTocOptionsFromElement(root: XmlElement): ReturnType<typeof parseTocInstrOptions> | undefined {
  const fldSimples = findDescendants(root, 'fldSimple');
  for (const el of fldSimples) {
    const instr = getAttr(el, 'instr');
    if (/^\s*TOC\b/i.test(instr)) {
      return parseTocInstrOptions(instr);
    }
  }

  const stack: Array<{ inResult: boolean; instr: string }> = [];
  const runs = findDescendants(root, 'r');
  for (const r of runs) {
    const fldChar = findDescendant(r, 'fldChar');
    if (fldChar) {
      const fType = getAttr(fldChar, 'fldCharType');
      if (fType === 'begin') {
        stack.push({ inResult: false, instr: '' });
        continue;
      }
      if (fType === 'separate') {
        if (stack.length > 0) {
          stack[stack.length - 1].inResult = true;
        }
        continue;
      }
      if (fType === 'end') {
        const frame = stack.pop();
        if (frame && /^\s*TOC\b/i.test(frame.instr)) {
          return parseTocInstrOptions(frame.instr);
        }
        continue;
      }
    }

    if (stack.length > 0 && !stack[stack.length - 1].inResult) {
      for (const instrEl of findDescendants(r, 'instrText')) {
        stack[stack.length - 1].instr += instrEl.textContent ?? '';
      }
    }
  }

  for (const frame of stack) {
    if (/^\s*TOC\b/i.test(frame.instr)) {
      return parseTocInstrOptions(frame.instr);
    }
  }
  return undefined;
}

function isCoverLikeText(text: string): boolean {
  const t = text.trim();
  if (!t) return false;
  return /(学位论文|毕业论文|毕业设计|硕士|博士|本科|题目|题\s*目|姓名|姓\s*名|学号|学\s*号|学院|院\s*系|专业|专\s*业|指导教师|导\s*师|日期|日\s*期|密级|分类号|学校代码|UDC|University|Thesis|Dissertation)/i.test(
    t,
  );
}

function skipXmlQuotedTagEnd(xml: string, start: number): { end: number; selfClosing: boolean } {
  let quote: string | null = null;
  const len = xml.length;
  for (let i = start; i < len; i++) {
    const ch = xml[i];
    if (quote) {
      if (ch === quote) quote = null;
      continue;
    }
    if (ch === '"' || ch === "'") {
      quote = ch;
      continue;
    }
    if (ch === '>') {
      let j = i - 1;
      while (j >= start && /\s/.test(xml[j])) j--;
      return { end: i, selfClosing: j >= start && xml[j] === '/' };
    }
  }
  return { end: len - 1, selfClosing: false };
}

function readTagNameAt(xml: string, pos: number): string {
  const len = xml.length;
  let end = pos;
  while (end < len && !/[\s/>]/.test(xml[end])) {
    end++;
  }
  return xml.slice(pos, end);
}

/**
 * Slices direct child XML elements of <w:body> verbatim from raw word/document.xml
 * without going through XMLSerializer (preserving DrawingML/VML/mc namespaces & attributes).
 */
export function sliceBodyChildXmls(
  docXmlStr: string,
): Array<{ tagName: string; localName: string; rawXml: string }> {
  const out: Array<{ tagName: string; localName: string; rawXml: string }> = [];
  const bodyMatch = docXmlStr.match(/<((?:w:)?body)(?=[\s>])/);
  if (!bodyMatch || bodyMatch.index === undefined) return out;
  const bodyTagName = bodyMatch[1];
  const openTag = skipXmlQuotedTagEnd(docXmlStr, bodyMatch.index + 1 + bodyTagName.length);
  if (openTag.selfClosing) return out;

  const len = docXmlStr.length;
  let i = openTag.end + 1;
  while (i < len) {
    if (/\s/.test(docXmlStr[i])) {
      i++;
      continue;
    }
    if (docXmlStr[i] !== '<') {
      const nextLt = docXmlStr.indexOf('<', i);
      if (nextLt < 0) break;
      i = nextLt;
      continue;
    }
    if (docXmlStr.startsWith('<!--', i)) {
      const endComment = docXmlStr.indexOf('-->', i + 4);
      i = endComment < 0 ? len : endComment + 3;
      continue;
    }
    if (docXmlStr.startsWith('<![CDATA[', i)) {
      const endCdata = docXmlStr.indexOf(']]>', i + 9);
      i = endCdata < 0 ? len : endCdata + 3;
      continue;
    }
    if (docXmlStr.startsWith('<?', i)) {
      const endPi = docXmlStr.indexOf('?>', i + 2);
      i = endPi < 0 ? len : endPi + 2;
      continue;
    }
    if (docXmlStr.startsWith('</', i)) {
      const closeName = readTagNameAt(docXmlStr, i + 2);
      const closeTag = skipXmlQuotedTagEnd(docXmlStr, i + 2 + closeName.length);
      if (closeName === bodyTagName || closeName.replace(/^.*:/, '') === 'body') {
        break;
      }
      i = closeTag.end + 1;
      continue;
    }

    const elemStart = i;
    const tagName = readTagNameAt(docXmlStr, i + 1);
    const openInfo = skipXmlQuotedTagEnd(docXmlStr, i + 1 + tagName.length);
    if (openInfo.selfClosing) {
      out.push({
        tagName,
        localName: tagName.replace(/^.*:/, ''),
        rawXml: docXmlStr.slice(elemStart, openInfo.end + 1),
      });
      i = openInfo.end + 1;
      continue;
    }

    let depth = 1;
    let cursor = openInfo.end + 1;
    while (cursor < len && depth > 0) {
      const nextLt = docXmlStr.indexOf('<', cursor);
      if (nextLt < 0) {
        cursor = len;
        break;
      }
      if (docXmlStr.startsWith('<!--', nextLt)) {
        const endC = docXmlStr.indexOf('-->', nextLt + 4);
        cursor = endC < 0 ? len : endC + 3;
        continue;
      }
      if (docXmlStr.startsWith('<![CDATA[', nextLt)) {
        const endCd = docXmlStr.indexOf(']]>', nextLt + 9);
        cursor = endCd < 0 ? len : endCd + 3;
        continue;
      }
      if (docXmlStr.startsWith('<?', nextLt)) {
        const endPi = docXmlStr.indexOf('?>', nextLt + 2);
        cursor = endPi < 0 ? len : endPi + 2;
        continue;
      }
      if (docXmlStr.startsWith('</', nextLt)) {
        const cName = readTagNameAt(docXmlStr, nextLt + 2);
        const cInfo = skipXmlQuotedTagEnd(docXmlStr, nextLt + 2 + cName.length);
        depth--;
        cursor = cInfo.end + 1;
      } else {
        const oName = readTagNameAt(docXmlStr, nextLt + 1);
        const oInfo = skipXmlQuotedTagEnd(docXmlStr, nextLt + 1 + oName.length);
        if (!oInfo.selfClosing) depth++;
        cursor = oInfo.end + 1;
      }
    }

    out.push({
      tagName,
      localName: tagName.replace(/^.*:/, ''),
      rawXml: docXmlStr.slice(elemStart, cursor),
    });
    i = cursor;
  }

  return out;
}

export function extractSectPrBreakType(sectPrXml: string): DocxSectionBreakType {
  const m = sectPrXml.match(/<(?:w:)?type\b[^>]*\b(?:w:)?val="([^"]+)"/);
  const val = m?.[1];
  if (val === 'continuous' || val === 'evenPage' || val === 'oddPage' || val === 'nextPage') {
    return val;
  }
  return 'nextPage';
}

export function stripSectPrFromXml(xml: string): string {
  return xml
    .replace(/<(?:w:)?sectPr\b[^>]*\/>/g, '')
    .replace(/<(?:w:)?sectPr\b[^>]*>[\s\S]*?<\/(?:w:)?sectPr>/g, '');
}

function extractSectPrFromXml(xml: string): string | undefined {
  const selfM = xml.match(/<(?:w:)?sectPr\b[^>]*\/>/);
  if (selfM) return selfM[0];
  const fullM = xml.match(/<(?:w:)?sectPr\b[^>]*>[\s\S]*?<\/(?:w:)?sectPr>/);
  return fullM ? fullM[0] : undefined;
}

function stripPageBreakBeforeFromXml(xml: string): string {
  return xml
    .replace(/<(?:w:)?pageBreakBefore\b[^>]*\/>/g, '')
    .replace(/<(?:w:)?pageBreakBefore\b[^>]*>[\s\S]*?<\/(?:w:)?pageBreakBefore>/g, '');
}

function stripPageBreakRunFromXml(xml: string): string {
  return xml
    .replace(/<(?:w:)?br\b[^>]*\b(?:w:)?type="page"[^>]*\/>/g, '')
    .replace(/<(?:w:)?br\b[^>]*\b(?:w:)?type="page"[^>]*>[\s\S]*?<\/(?:w:)?br>/g, '');
}

function formatSectionBreakTypeLabel(breakType: DocxSectionBreakType): string {
  switch (breakType) {
    case 'continuous':
      return '连续 / Continuous';
    case 'evenPage':
      return '偶数页 / Even Page';
    case 'oddPage':
      return '奇数页 / Odd Page';
    default:
      return '下一页 / Next Page';
  }
}

/**
 * Parses a real .docx binary into structured blocks, comments, revisions,
 * formulas, images, footnotes, and protected Zotero/EndNote citation fields.
 */
export async function parseDocxBytes(input: Uint8Array | ArrayBuffer): Promise<ParsedDocxBundle> {
  const rawBytes = input instanceof Uint8Array ? input : new Uint8Array(input);
  const zip = await JSZip.loadAsync(rawBytes);
  const parser = new DOMParser();
  const serializer = new XMLSerializer();

  const docXmlStr = await zip.file('word/document.xml')?.async('string');
  if (!docXmlStr) {
    throw new Error('Invalid .docx archive: missing word/document.xml');
  }
  const docDom = parser.parseFromString(docXmlStr, 'application/xml');

  // 0. Parse word/styles.xml & docProps/core.xml
  const stylesXmlStr = await zip.file('word/styles.xml')?.async('string');
  const { stylesMap, styleRPrMap, docDefaultsPPrXml, docDefaultsRPrXml } = parseStylesXml(
    stylesXmlStr,
    parser,
    serializer,
  );
  const coreXmlStr = await zip.file('docProps/core.xml')?.async('string');
  const coreProperties = parseCorePropertiesXml(coreXmlStr);

  // 1. Parse comments.xml
  const commentsMap: Record<string, CommentMeta> = {};
  const commentsXmlStr = await zip.file('word/comments.xml')?.async('string');
  if (commentsXmlStr) {
    const cDom = parser.parseFromString(commentsXmlStr, 'application/xml');
    const cNodes = cDom.getElementsByTagName('*');
    for (let i = 0; i < cNodes.length; i++) {
      const el = cNodes[i];
      if (localName(el) === 'comment') {
        const id = getAttr(el, 'id');
        const author = getAttr(el, 'author') || '批注者';
        const date = getAttr(el, 'date') || new Date().toISOString();
        const text = (el.textContent ?? '').trim();
        if (id) commentsMap[id] = { id, author, date, text };
      }
    }
  }

  // 2. Parse footnotes.xml & endnotes.xml
  const footnotesMap: Record<string, string> = {};
  for (const fnPath of ['word/footnotes.xml', 'word/endnotes.xml']) {
    const fnXml = await zip.file(fnPath)?.async('string');
    if (fnXml) {
      const fDom = parser.parseFromString(fnXml, 'application/xml');
      const all = fDom.getElementsByTagName('*');
      for (let i = 0; i < all.length; i++) {
        const el = all[i];
        const ln = localName(el);
        if (ln === 'footnote' || ln === 'endnote') {
          const id = getAttr(el, 'id');
          if (id && Number(id) > 0) {
            footnotesMap[`${ln}:${id}`] = (el.textContent ?? '').trim();
          }
        }
      }
    }
  }

  // 3. Parse relationships & extract embedded media assets
  const relTargetMap: Record<string, string> = {};
  const relsXmlStr = await zip.file('word/_rels/document.xml.rels')?.async('string');
  if (relsXmlStr) {
    const rDom = parser.parseFromString(relsXmlStr, 'application/xml');
    const rels = rDom.getElementsByTagName('*');
    for (let i = 0; i < rels.length; i++) {
      const el = rels[i];
      if (localName(el) === 'Relationship') {
        const id = el.getAttribute('Id') || '';
        const target = el.getAttribute('Target') || '';
        if (id && target) relTargetMap[id] = target;
      }
    }
  }

  const mediaAssets: Record<string, MediaAsset> = {};
  const headerTextByRId: Record<string, string> = {};
  const footerTextByRId: Record<string, string> = {};
  const extractHeaderFooterText = (xmlStr: string): string => {
    try {
      const hDom = parser.parseFromString(xmlStr, 'application/xml');
      const all = hDom.getElementsByTagName('*');
      let txt = '';
      let inFld = false;
      let inRes = false;
      let instr = '';
      for (let i = 0; i < all.length; i++) {
        const el = all[i];
        const ln = localName(el);
        if (ln === 'fldChar') {
          const ft = getAttr(el, 'fldCharType');
          if (ft === 'begin') {
            inFld = true;
            inRes = false;
            instr = '';
          } else if (ft === 'separate') {
            inRes = true;
          } else if (ft === 'end') {
            if (/\bPAGE\b/.test(instr.toUpperCase())) txt += '{PAGE}';
            else if (/\bNUMPAGES\b/.test(instr.toUpperCase())) txt += '{NUMPAGES}';
            inFld = false;
            inRes = false;
            instr = '';
          }
        } else if (ln === 'instrText' && inFld && !inRes) {
          instr += el.textContent ?? '';
        } else if (ln === 't' && (!inFld || !inRes)) {
          txt += el.textContent ?? '';
        }
      }
      return txt.trim();
    } catch {
      return '';
    }
  };
  for (const [rId, target] of Object.entries(relTargetMap)) {
    const zipPath = target.startsWith('word/') ? target : `word/${target.replace(/^\//, '')}`;
    const fileEntry = zip.file(zipPath);
    if (fileEntry && /media\//i.test(zipPath)) {
      const bytes = await fileEntry.async('uint8array');
      const mimeType = mimeFromExt(zipPath);
      const filename = zipPath.split('/').pop() || `${rId}.bin`;
      mediaAssets[rId] = {
        id: rId,
        filename,
        mimeType,
        dataUrl: `data:${mimeType};base64,${uint8ToBase64(bytes)}`,
      };
    } else if (fileEntry && /header.*\.xml$/i.test(zipPath)) {
      headerTextByRId[rId] = extractHeaderFooterText(await fileEntry.async('string'));
    } else if (fileEntry && /footer.*\.xml$/i.test(zipPath)) {
      footerTextByRId[rId] = extractHeaderFooterText(await fileEntry.async('string'));
    }
  }
  const settingsXmlStr = await zip.file('word/settings.xml')?.async('string');
  const evenAndOddHeaders = Boolean(settingsXmlStr && /<(?:w:)?evenAndOddHeaders\b/.test(settingsXmlStr));

  // 4. Walk word/document.xml body
  const bodyEl = docDom.getElementsByTagName('*');
  let bodyNode: XmlElement | null = null;
  for (let i = 0; i < bodyEl.length; i++) {
    if (localName(bodyEl[i]) === 'body') {
      bodyNode = bodyEl[i];
      break;
    }
  }
  if (!bodyNode) {
    throw new Error('Invalid .docx archive: missing w:body');
  }

  const revisionsMap: Record<string, RevisionMeta> = {};
  const citationsSidecar: CitationSidecarEntry[] = [];
  const activeCommentIds = new Set<string>();
  let revCounter = 1;
  let citCounter = 1;
  let blockIndex = 0;

  const blocks: ParsedBlock[] = [];
  const bodyRawNodes: BodyRawNode[] = [];
  const rawBodyChildren = sliceBodyChildXmls(docXmlStr);
  let rawChildCursor = 0;

  const takeVerbatimBodyChildXml = (el: XmlElement): string => {
    const ln = localName(el);
    for (let k = rawChildCursor; k < rawBodyChildren.length; k++) {
      if (rawBodyChildren[k].localName === ln) {
        rawChildCursor = k + 1;
        return rawBodyChildren[k].rawXml;
      }
    }
    return serializer.serializeToString(el);
  };

  interface IntermediateBodyItem {
    origIndex: number;
    kind: 'paragraph-draft' | 'block';
    block?: ParsedBlock;
    // Paragraph draft fields
    rawXml?: string;
    headingLevel?: number;
    pStyleId?: string;
    pPrXml?: string;
    pPrRPrXml?: string;
    hasPageBreakBefore?: boolean;
    hasPageBreakAfter?: boolean;
    hasReviewMarkup?: boolean;
    sectionBreakXml?: string;
    sectionBreakType?: DocxSectionBreakType;
    detectedTocField?: {
      minLevel: number;
      maxLevel: number;
      showPageNumbers: boolean;
      hyperlinks: boolean;
    };
    unclosedTocField?: {
      minLevel: number;
      maxLevel: number;
      showPageNumbers: boolean;
      hyperlinks: boolean;
    };
    unclosedTocDepth?: number;
    fieldDepthDelta?: number;
    paraMarkRevision?: ParaMarkRevision;
    tokens?: ParagraphToken[];
  }

  const INVISIBLE_PARAGRAPH_NODES = new Set([
    'proofErr',
    'bookmarkStart',
    'bookmarkEnd',
    'permStart',
    'permEnd',
    'moveFromRangeStart',
    'moveFromRangeEnd',
    'moveToRangeStart',
    'moveToRangeEnd',
  ]);

  const parseParagraphDraft = (
    pEl: XmlElement,
    origIndex: number,
    verbatimRawXml?: string,
  ): IntermediateBodyItem => {
    const rawXml = verbatimRawXml ?? serializer.serializeToString(pEl);
    const headingLevel = detectHeadingLevel(pEl, stylesMap);
    const tokens: ParagraphToken[] = [];
    let hasPageBreakBefore = false;
    let hasPageBreakAfter = false;
    let hasReviewMarkup = false;

    const pPr = childElements(pEl).find((c) => localName(c) === 'pPr');
    const pPrXml = pPr ? serializer.serializeToString(pPr) : undefined;
    const pStyleEl = pPr ? childElements(pPr).find((c) => localName(c) === 'pStyle') : undefined;
    const pStyleId = pStyleEl ? getAttr(pStyleEl, 'val') || undefined : undefined;
    const pPrRPrEl = pPr ? childElements(pPr).find((c) => localName(c) === 'rPr') : undefined;
    const pPrRPrXml = pPrRPrEl ? serializer.serializeToString(pPrRPrEl) : undefined;

    let paraMarkRevision: ParaMarkRevision | undefined;
    if (pPrRPrEl) {
      const pmEl = childElements(pPrRPrEl).find(
        (c) => localName(c) === 'ins' || localName(c) === 'del',
      );
      if (pmEl) {
        hasReviewMarkup = true;
        paraMarkRevision = {
          kind: localName(pmEl) === 'del' ? 'delete' : 'insert',
          author: getAttr(pmEl, 'author') || '导师',
          date: getAttr(pmEl, 'date') || new Date().toISOString(),
        };
      }
    }

    let sectionBreakXml: string | undefined;
    let sectionBreakType: DocxSectionBreakType | undefined;
    if (pPr) {
      const pbbEl = childElements(pPr).find((c) => localName(c) === 'pageBreakBefore');
      if (pbbEl) {
        const val = getAttr(pbbEl, 'val').toLowerCase();
        if (val !== '0' && val !== 'false') {
          hasPageBreakBefore = true;
        }
      }
      const sectEl = childElements(pPr).find((c) => localName(c) === 'sectPr');
      if (sectEl) {
        sectionBreakXml = extractSectPrFromXml(rawXml) ?? serializer.serializeToString(sectEl);
        sectionBreakType = extractSectPrBreakType(sectionBreakXml);
      }
    }

    const extractRPrXml = (rEl: XmlElement): string | undefined => {
      const rPr = childElements(rEl).find((c) => localName(c) === 'rPr');
      return rPr ? serializer.serializeToString(rPr) : undefined;
    };

    const pushToken = (
      kind: ParagraphToken['kind'],
      text: string,
      opts?: {
        rPrXml?: string;
        isProtected?: boolean;
        author?: string;
        date?: string;
      },
    ) => {
      if (!text) return;
      tokens.push({
        kind,
        text,
        commentIds: Array.from(activeCommentIds),
        rPrXml: opts?.rPrXml,
        isProtected: opts?.isProtected,
        author: opts?.author,
        date: opts?.date,
      });
    };

    const readPlainRunText = (el: XmlElement): string => {
      let txt = '';
      const walk = (n: XmlNode) => {
        const ln = localName(n);
        if (ln === 'rPr' || ln === 'pPr' || ln === 'instrText' || ln === 'fldChar') {
          return;
        }
        if (ln === 't' || ln === 'delText') {
          txt += n.textContent ?? '';
          return;
        }
        if (ln === 'tab') {
          txt += ' ';
          return;
        }
        if (ln === 'br') {
          const brType = getAttr(n as XmlElement, 'type');
          if (brType === 'page') {
            if (tokens.length === 0 && txt.length === 0) hasPageBreakBefore = true;
            else hasPageBreakAfter = true;
          } else {
            txt += '\n';
          }
          return;
        }
        for (let k = 0; k < n.childNodes.length; k++) {
          walk(n.childNodes[k]);
        }
      };
      walk(el);
      return txt;
    };

    const readRevisionText = (el: XmlElement, mode: 'ins' | 'del'): string => {
      let txt = '';
      const walk = (n: XmlNode) => {
        if (n.nodeType !== 1) return;
        const nEl = n as XmlElement;
        const ln = localName(nEl);
        if (ln === 'rPr' || ln === 'pPr' || ln === 'instrText' || ln === 'fldChar') {
          return;
        }
        if (mode === 'ins') {
          if (ln === 'del' || ln === 'delText' || ln === 'moveFrom') return;
          if (ln === 't') {
            txt += nEl.textContent ?? '';
            return;
          }
        } else {
          if (ln === 'ins' || ln === 'moveTo') return;
          if (ln === 'delText' || ln === 't') {
            txt += nEl.textContent ?? '';
            return;
          }
        }
        if (ln === 'tab') {
          txt += ' ';
          return;
        }
        if (ln === 'br') {
          const brType = getAttr(nEl, 'type');
          if (brType === 'page') {
            if (tokens.length === 0 && txt.length === 0) hasPageBreakBefore = true;
            else hasPageBreakAfter = true;
          } else {
            txt += '\n';
          }
          return;
        }
        if (ln === 'oMath') {
          txt += `$${ommlNodeToLatex(nEl)}$`;
          return;
        }
        if (ln === 'oMathPara') {
          txt += `\n$$\n${ommlNodeToLatex(nEl)}\n$$\n`;
          return;
        }
        if (ln === 'footnoteReference' || ln === 'endnoteReference') {
          const fid = getAttr(nEl, 'id');
          const key = `${ln.startsWith('footnote') ? 'footnote' : 'endnote'}:${fid}`;
          if (fid && footnotesMap[key]) {
            txt += `[^fn${fid}]`;
          }
          return;
        }
        if (mode === 'ins' && ln === 'blip') {
          const rEmbed = getAttr(nEl, 'embed');
          if (rEmbed && mediaAssets[rEmbed]) {
            txt += `![${mediaAssets[rEmbed].filename}](arc-media://${rEmbed})`;
          }
          return;
        }
        for (let k = 0; k < nEl.childNodes.length; k++) {
          walk(nEl.childNodes[k]);
        }
      };
      walk(el);
      return txt;
    };

    const readFirstRunRPr = (el: XmlElement): string | undefined => {
      if (localName(el) === 'r') return extractRPrXml(el);
      const rChild = childElements(el).find((c) => localName(c) === 'r');
      return rChild ? extractRPrXml(rChild) : undefined;
    };

    // Track field code state with a proper stack (handles nested TOC -> HYPERLINK -> PAGEREF)
    interface ComplexFieldFrame {
      inResult: boolean;
      instr: string;
      resultText: string;
      nodesXml: string[];
    }
    const fieldStack: ComplexFieldFrame[] = [];
    let fieldBeginCount = 0;
    let fieldEndCount = 0;
    let detectedTocField:
      | { minLevel: number; maxLevel: number; showPageNumbers: boolean; hyperlinks: boolean }
      | undefined;

    const processChildren = (children: XmlElement[]) => {
      for (let i = 0; i < children.length; i++) {
        const child = children[i];
        const ln = localName(child);

        if (ln === 'pPr' || INVISIBLE_PARAGRAPH_NODES.has(ln)) continue;

        if (ln === 'commentRangeStart') {
          hasReviewMarkup = true;
          const cid = getAttr(child, 'id');
          if (cid) activeCommentIds.add(cid);
          continue;
        }
        if (ln === 'commentRangeEnd') {
          const cid = getAttr(child, 'id');
          if (cid) activeCommentIds.delete(cid);
          continue;
        }

        if (ln === 'fldSimple') {
          const instr = getAttr(child, 'instr');
          if (/^\s*TOC\b/i.test(instr)) {
            detectedTocField = parseTocInstrOptions(instr);
            continue;
          }
          processChildren(childElements(child));
          continue;
        }

        // Check Word complex field (w:fldChar begin -> instrText -> separate -> result -> end)
        if (ln === 'r') {
          const rPrXml = extractRPrXml(child);
          const fldChar = findDescendant(child, 'fldChar');
          if (fldChar) {
            const fType = getAttr(fldChar, 'fldCharType');
            if (fType === 'begin') {
              fieldBeginCount += 1;
              fieldStack.push({
                inResult: false,
                instr: '',
                resultText: '',
                nodesXml: [serializer.serializeToString(child)],
              });
              continue;
            }
            if (fType === 'separate') {
              if (fieldStack.length > 0) {
                const top = fieldStack[fieldStack.length - 1];
                top.inResult = true;
                top.nodesXml.push(serializer.serializeToString(child));
              }
              continue;
            }
            if (fType === 'end') {
              fieldEndCount += 1;
              if (fieldStack.length === 0) {
                continue;
              }
              const frame = fieldStack.pop()!;
              frame.nodesXml.push(serializer.serializeToString(child));
              const upperInstr = frame.instr.toUpperCase();
              if (/^\s*TOC\b/i.test(upperInstr)) {
                detectedTocField = parseTocInstrOptions(frame.instr);
              } else if (fieldStack.length > 0) {
                const parent = fieldStack[fieldStack.length - 1];
                parent.nodesXml.push(...frame.nodesXml);
                if (parent.inResult) {
                  parent.resultText += frame.resultText;
                }
              } else if (upperInstr.includes('ZOTERO') || upperInstr.includes('EN.CITE')) {
                const rawFieldXml = frame.nodesXml.join('');
                const provider = upperInstr.includes('ZOTERO') ? 'zotero' : 'endnote';
                const placeholder = `[@${provider}:${String(citCounter++).padStart(3, '0')}]`;
                citationsSidecar.push({
                  placeholder,
                  provider,
                  rawXml: rawFieldXml,
                  displayText: frame.resultText.trim() || placeholder,
                });
                pushToken('text', placeholder, { rPrXml, isProtected: true });
              } else {
                pushToken('text', frame.resultText || '', { rPrXml });
              }
              continue;
            }
          }

          if (fieldStack.length > 0) {
            const top = fieldStack[fieldStack.length - 1];
            top.nodesXml.push(serializer.serializeToString(child));
            if (!top.inResult) {
              for (const instr of findDescendants(child, 'instrText')) {
                top.instr += instr.textContent ?? '';
              }
            } else {
              top.resultText += readPlainRunText(child);
            }
            continue;
          }

          // Check embedded image (a:blip r:embed)
          const blip = findDescendant(child, 'blip');
          if (blip) {
            const rEmbed = getAttr(blip, 'embed');
            if (rEmbed && mediaAssets[rEmbed]) {
              pushToken('text', `![${mediaAssets[rEmbed].filename}](arc-media://${rEmbed})`, {
                rPrXml,
                isProtected: true,
              });
              continue;
            }
          }

          // Check footnote / endnote reference
          const fnRef = findDescendant(child, 'footnoteReference') || findDescendant(child, 'endnoteReference');
          if (fnRef) {
            const fid = getAttr(fnRef, 'id');
            const key = `${localName(fnRef).startsWith('footnote') ? 'footnote' : 'endnote'}:${fid}`;
            if (fid && footnotesMap[key]) {
              pushToken('text', `[^fn${fid}]`, { rPrXml, isProtected: true });
              continue;
            }
          }

          // Check inline OMML inside run or plain text
          const inlineMath = findDescendant(child, 'oMath');
          if (inlineMath) {
            pushToken('text', `$${ommlNodeToLatex(inlineMath)}$`, { rPrXml });
          } else {
            pushToken('text', readPlainRunText(child), { rPrXml });
          }
          continue;
        }

        // OMML math directly under w:p
        if (ln === 'oMath') {
          pushToken('text', `$${ommlNodeToLatex(child)}$`);
          continue;
        }
        if (ln === 'oMathPara') {
          pushToken('text', `\n$$\n${ommlNodeToLatex(child)}\n$$\n`, { isProtected: true });
          continue;
        }

        // Track Changes: w:del / w:moveFrom and w:ins / w:moveTo
        if (ln === 'del' || ln === 'moveFrom') {
          hasReviewMarkup = true;
          const delAuthor = getAttr(child, 'author') || '导师';
          const delDate = getAttr(child, 'date') || new Date().toISOString();
          const delText = readRevisionText(child, 'del');
          if (delText) {
            pushToken('del', delText, {
              rPrXml: readFirstRunRPr(child),
              author: delAuthor,
              date: delDate,
            });
          }
          continue;
        }

        if (ln === 'ins' || ln === 'moveTo') {
          hasReviewMarkup = true;
          const insAuthor = getAttr(child, 'author') || '导师';
          const insDate = getAttr(child, 'date') || new Date().toISOString();
          const insText = readRevisionText(child, 'ins');
          if (insText) {
            pushToken('ins', insText, {
              rPrXml: readFirstRunRPr(child),
              author: insAuthor,
              date: insDate,
            });
          }
          continue;
        }

        // Nested containers (hyperlink, smartTag, customXml, inline sdt): walk children recursively
        if (ln === 'hyperlink' || ln === 'smartTag' || ln === 'customXml') {
          processChildren(childElements(child));
          continue;
        }
        if (ln === 'sdt') {
          const sdtContent = childElements(child).find((c) => localName(c) === 'sdtContent');
          processChildren(childElements(sdtContent ?? child));
        }
      }
    };

    processChildren(childElements(pEl));

    const tocFrameIdx = fieldStack.findIndex((f) => /^\s*TOC\b/i.test(f.instr));
    const unclosedTocField =
      tocFrameIdx >= 0 ? parseTocInstrOptions(fieldStack[tocFrameIdx].instr) : undefined;
    const unclosedTocDepth =
      tocFrameIdx >= 0 ? fieldStack.length - tocFrameIdx : undefined;

    return {
      origIndex,
      kind: 'paragraph-draft',
      rawXml,
      headingLevel,
      pStyleId,
      pPrXml,
      pPrRPrXml,
      hasPageBreakBefore,
      hasPageBreakAfter,
      hasReviewMarkup,
      sectionBreakXml,
      sectionBreakType,
      detectedTocField,
      unclosedTocField,
      unclosedTocDepth,
      fieldDepthDelta: fieldBeginCount - fieldEndCount,
      paraMarkRevision,
      tokens,
    };
  };

  const finalizeParagraphDraft = (
    draft: IntermediateBodyItem,
    finalIndex: number,
    options?: { localRevisionsOnly?: boolean },
  ): ParsedBlock => {
    let localRevCounter = 1;
    const { segments, revisions } = coalesceParagraphTokens(draft.tokens ?? [], {
      insertionAnchorToken: INSERTION_ANCHOR_TOKEN,
      nextRevId: () =>
        options?.localRevisionsOnly ? `cell_rev_${localRevCounter++}` : `rev_${revCounter++}`,
    });

    if (!options?.localRevisionsOnly) {
      for (const rev of revisions) {
        revisionsMap[rev.id] = rev;
      }
    }

    // Compute dominant run style by cumulative character length
    const rPrCounts = new Map<string, number>();
    for (const seg of segments) {
      if (seg.rPrXml && seg.text !== INSERTION_ANCHOR_TOKEN) {
        rPrCounts.set(seg.rPrXml, (rPrCounts.get(seg.rPrXml) ?? 0) + seg.text.length);
      }
    }
    let dominantRPrXml: string | undefined;
    let bestCount = -1;
    for (const [xml, cnt] of rPrCounts.entries()) {
      if (cnt > bestCount) {
        bestCount = cnt;
        dominantRPrXml = xml;
      }
    }
    if (!dominantRPrXml && draft.pPrRPrXml) {
      dominantRPrXml = draft.pPrRPrXml;
    }

    const previewText = segments.map((s) => s.text).join('').trim();
    const isEmpty = previewText.length === 0;
    const isSectionBreakOnly = Boolean(draft.sectionBreakXml) && isEmpty;
    const isPageBreakOnly =
      !isSectionBreakOnly && Boolean(draft.hasPageBreakAfter || draft.hasPageBreakBefore) && isEmpty;
    const hasExplicitBreakAfter = Boolean(draft.hasPageBreakAfter || draft.sectionBreakXml);

    let bodyRawXml = draft.rawXml ?? '';
    let pPrXml = draft.pPrXml;
    if (!isEmpty) {
      if (draft.sectionBreakXml) {
        bodyRawXml = stripSectPrFromXml(bodyRawXml);
        if (pPrXml) pPrXml = stripSectPrFromXml(pPrXml);
      }
      if (draft.hasPageBreakBefore) {
        bodyRawXml = stripPageBreakBeforeFromXml(bodyRawXml);
        if (pPrXml) pPrXml = stripPageBreakBeforeFromXml(pPrXml);
      }
      if (draft.hasPageBreakAfter) {
        bodyRawXml = stripPageBreakRunFromXml(bodyRawXml);
      }
    }

    const kind: ParsedBlock['kind'] = draft.detectedTocField
      ? 'toc'
      : isSectionBreakOnly
        ? 'section-break'
        : isPageBreakOnly
          ? 'page-break'
          : draft.headingLevel
            ? 'heading'
            : 'paragraph';

    return {
      index: finalIndex,
      kind,
      headingLevel: draft.headingLevel,
      pStyleId: draft.pStyleId,
      pPrXml,
      dominantRPrXml,
      hasReviewMarkup: Boolean(draft.hasReviewMarkup),
      previewText: draft.detectedTocField
        ? '[目录 / Table of Contents]'
        : isSectionBreakOnly
          ? `[分节符 (${formatSectionBreakTypeLabel(draft.sectionBreakType ?? 'nextPage')}) / Section Break]`
          : isPageBreakOnly
            ? '[分页符 / Page Break]'
            : previewText,
      rawXml: draft.rawXml ?? '',
      bodyRawXml,
      hasExplicitBreakAfter,
      hasPageBreakBefore: draft.hasPageBreakBefore,
      hasPageBreakAfter: draft.hasPageBreakAfter,
      sectionBreakXml: draft.sectionBreakXml,
      sectionBreakType: draft.sectionBreakType,
      ...(draft.detectedTocField
        ? {
            tocMinLevel: draft.detectedTocField.minLevel,
            tocMaxLevel: draft.detectedTocField.maxLevel,
            tocShowPageNumbers: draft.detectedTocField.showPageNumbers,
            tocHyperlinks: draft.detectedTocField.hyperlinks,
          }
        : {}),
      isCoverSdt: false,
      segments,
    };
  };

  const isNormalParagraphDraft = (item: IntermediateBodyItem): boolean => {
    if (item.kind !== 'paragraph-draft') return false;
    if (item.detectedTocField || item.headingLevel) return false;
    const hasTokens = (item.tokens?.length ?? 0) > 0;
    if (!hasTokens && (item.sectionBreakXml || item.hasPageBreakAfter || item.hasPageBreakBefore)) {
      return false;
    }
    return true;
  };

  const intermediateItems: IntermediateBodyItem[] = [];
  let tocFieldDepth = 0;
  let inStaticTocRun = false;

  for (const child of childElements(bodyNode)) {
    const ln = localName(child);
    if (ln === 'sectPr') continue;
    const rawChildXml = takeVerbatimBodyChildXml(child);

    if (ln === 'sdt') {
      inStaticTocRun = false;
      const docPartGallery = findDescendant(child, 'docPartGallery');
      const galleryVal = getAttr(docPartGallery, 'val');
      const isCoverSdt = /cover/i.test(galleryVal);

      // Detect TOC SDT via docPartGallery, embedded TOC field instruction, or TOC1..9 paragraph styles
      const sdtContent = childElements(child).find((c) => localName(c) === 'sdtContent') ?? child;
      const tocOpts = extractTocOptionsFromElement(sdtContent);
      let hasTocStyle = false;
      const pStyles = findDescendants(sdtContent, 'pStyle');
      for (const ps of pStyles) {
        if (isTocParagraphStyle(getAttr(ps, 'val'), stylesMap)) {
          hasTocStyle = true;
          break;
        }
      }

      const isTocSdt =
        !isCoverSdt &&
        (/table of contents|\btoc\b|\u76ee\u5f55/i.test(galleryVal) ||
          Boolean(tocOpts) ||
          hasTocStyle);

      if (isTocSdt) {
        // If sdtContent contains a leading TOCHeading / "目录" / "Contents" paragraph, preserve it as its own block
        const sdtParagraphs = childElements(sdtContent).filter((c) => localName(c) === 'p');
        if (sdtParagraphs.length > 0) {
          const firstP = sdtParagraphs[0];
          const firstPStyle = getAttr(findDescendant(firstP, 'pStyle'), 'val');
          const firstText = (firstP.textContent ?? '').trim();
          const hasTocInstrInFirst = Boolean(extractTocOptionsFromElement(firstP));
          if (
            !hasTocInstrInFirst &&
            !isTocParagraphStyle(firstPStyle, stylesMap) &&
            firstText.length > 0 &&
            (isTocHeadingStyle(firstPStyle, stylesMap) ||
              /^(?:\u76ee\s*\u5f55|Contents|Table of Contents)$/i.test(firstText))
          ) {
            const headingIdx = blockIndex++;
            const headingXml = serializer.serializeToString(firstP);
            intermediateItems.push(parseParagraphDraft(firstP, headingIdx, headingXml));
            bodyRawNodes.push({ localName: 'p', rawXml: headingXml, blockIndex: headingIdx });
          }
        }
        const idx = blockIndex++;
        intermediateItems.push({
          origIndex: idx,
          kind: 'block',
          block: {
            index: idx,
            kind: 'toc',
            previewText: '[目录 / Table of Contents]',
            rawXml: rawChildXml,
            hasExplicitBreakAfter: false,
            isCoverSdt: false,
            ...(tocOpts
              ? {
                  tocMinLevel: tocOpts.minLevel,
                  tocMaxLevel: tocOpts.maxLevel,
                  tocShowPageNumbers: tocOpts.showPageNumbers,
                  tocHyperlinks: tocOpts.hyperlinks,
                }
              : {}),
            segments: [],
          },
        });
        bodyRawNodes.push({ localName: ln, rawXml: rawChildXml, blockIndex: idx });
        continue;
      }

      const text = (child.textContent ?? '').trim();
      const idx = blockIndex++;
      intermediateItems.push({
        origIndex: idx,
        kind: 'block',
        block: {
          index: idx,
          kind: isCoverSdt ? 'sdt-cover' : 'paragraph',
          previewText: text || '[文档内容控件]',
          rawXml: rawChildXml,
          hasExplicitBreakAfter: isCoverSdt,
          isCoverSdt,
          segments: text ? [{ text, commentIds: [] }] : [],
        },
      });
      bodyRawNodes.push({ localName: ln, rawXml: rawChildXml, blockIndex: idx });
      continue;
    }

    if (ln === 'p') {
      const idx = blockIndex++;
      const draft = parseParagraphDraft(child, idx, rawChildXml);
      if (tocFieldDepth > 0 && draft.headingLevel === undefined) {
        tocFieldDepth += draft.fieldDepthDelta ?? 0;
        if (tocFieldDepth <= 0) {
          tocFieldDepth = 0;
        }
        bodyRawNodes.push({ localName: ln, rawXml: rawChildXml });
        continue;
      }
      tocFieldDepth = 0;
      if (draft.unclosedTocField) {
        inStaticTocRun = false;
        draft.detectedTocField = draft.unclosedTocField;
        tocFieldDepth = Math.max(1, draft.unclosedTocDepth ?? 1);
      } else if (!draft.detectedTocField && isTocParagraphStyle(draft.pStyleId, stylesMap)) {
        const lvl = Math.min(6, Math.max(1, parseTocStyleLevel(draft.pStyleId, stylesMap) ?? 3));
        if (inStaticTocRun) {
          const prev = intermediateItems[intermediateItems.length - 1];
          if (prev?.detectedTocField && lvl > prev.detectedTocField.maxLevel) {
            prev.detectedTocField.maxLevel = lvl;
          }
          bodyRawNodes.push({ localName: ln, rawXml: rawChildXml });
          continue;
        }
        inStaticTocRun = true;
        draft.detectedTocField = {
          minLevel: 1,
          maxLevel: Math.max(3, lvl),
          showPageNumbers: true,
          hyperlinks: true,
        };
      } else {
        inStaticTocRun = false;
      }
      intermediateItems.push(draft);
      bodyRawNodes.push({ localName: ln, rawXml: rawChildXml, blockIndex: idx });
      continue;
    }

    if (ln === 'tbl') {
      inStaticTocRun = false;
      const rows: string[][] = [];
      for (const tr of childElements(child).filter((c) => localName(c) === 'tr')) {
        const rowCells: string[] = [];
        for (const tc of childElements(tr).filter((c) => localName(c) === 'tc')) {
          const cellText = childElements(tc)
            .filter((c) => localName(c) === 'p')
            .map((p) => {
              const cellDraft = parseParagraphDraft(p, -1);
              const parsedCell = finalizeParagraphDraft(cellDraft, -1, { localRevisionsOnly: true });
              return parsedCell.segments.map((s) => s.text).join('').trim();
            })
            .join(' ');
          rowCells.push(cellText);
        }
        if (rowCells.length > 0) rows.push(rowCells);
      }
      const idx = blockIndex++;
      intermediateItems.push({
        origIndex: idx,
        kind: 'block',
        block: {
          index: idx,
          kind: 'table',
          previewText: `[表格 ${rows.length}×${rows[0]?.length ?? 0}] ${rows[0]?.join(' | ') ?? ''}`,
          rawXml: rawChildXml,
          hasExplicitBreakAfter: false,
          isCoverSdt: false,
          segments: [],
          tableRows: rows,
        },
      });
      bodyRawNodes.push({ localName: ln, rawXml: rawChildXml, blockIndex: idx });
      continue;
    }

    // Preserve auxiliary direct children (bookmarkStart/End, customXml, altChunk) verbatim
    bodyRawNodes.push({ localName: ln, rawXml: rawChildXml });
  }

  const absorbedOrigToTargetItem = new Map<number, IntermediateBodyItem>();
  const stitchedItems = stitchParagraphTokenBlocks(intermediateItems, {
    isNormalParagraph: isNormalParagraphDraft,
    getTokens: (it) => it.tokens ?? [],
    setTokens: (it, tokens) => {
      it.tokens = tokens;
    },
    getParaMarkRevision: (it) => it.paraMarkRevision,
    setParaMarkRevision: (it, rev) => {
      it.paraMarkRevision = rev;
    },
    hasPageBreakBefore: (it) => Boolean(it.hasPageBreakBefore),
    hasPageBreakAfter: (it) => Boolean(it.hasPageBreakAfter),
    hasSectionBreak: (it) => Boolean(it.sectionBreakXml),
    copyTrailingBreakProps: (from, to) => {
      to.hasPageBreakAfter = from.hasPageBreakAfter;
      to.sectionBreakXml = from.sectionBreakXml;
      to.sectionBreakType = from.sectionBreakType;
    },
    markReviewMarkup: (it) => {
      it.hasReviewMarkup = true;
    },
    onMerged: (absorbed, target) => {
      absorbedOrigToTargetItem.set(absorbed.origIndex, target);
    },
  });

  const itemFinalIndexMap = new Map<IntermediateBodyItem, number>();
  for (let i = 0; i < stitchedItems.length; i++) {
    const it = stitchedItems[i];
    itemFinalIndexMap.set(it, i);
    if (it.kind === 'block' && it.block) {
      it.block.index = i;
      blocks.push(it.block);
    } else {
      blocks.push(finalizeParagraphDraft(it, i));
    }
  }

  const origIndexToFinalBlockIndex = new Map<number, number>();
  for (const it of intermediateItems) {
    const finalIdx = itemFinalIndexMap.get(it);
    if (finalIdx !== undefined) {
      origIndexToFinalBlockIndex.set(it.origIndex, finalIdx);
    }
  }
  for (const [absorbedOrig, targetItem] of absorbedOrigToTargetItem.entries()) {
    const finalIdx = itemFinalIndexMap.get(targetItem);
    if (finalIdx !== undefined) {
      origIndexToFinalBlockIndex.set(absorbedOrig, finalIdx);
    }
  }
  for (const rawNode of bodyRawNodes) {
    if (rawNode.blockIndex !== undefined) {
      rawNode.blockIndex = origIndexToFinalBlockIndex.get(rawNode.blockIndex) ?? rawNode.blockIndex;
    }
  }

  // 5. Smart Cover / Front-Matter Detection:
  // Prefer locating the Chinese Abstract heading line first so all cover & front-matter
  // blocks before the Chinese abstract are preserved losslessly.
  let detectedCoverEndIndex = 0;
  const scanLimit = Math.min(blocks.length, 150);
  let resolvedInPass1 = false;
  for (let i = 0; i < scanLimit; i++) {
    const b = blocks[i];
    if (
      b.kind !== 'page-break' &&
      b.kind !== 'section-break' &&
      b.kind !== 'toc' &&
      isZhAbstractHeadingText(b.previewText)
    ) {
      detectedCoverEndIndex = i;
      resolvedInPass1 = true;
      break;
    }
  }
  if (!resolvedInPass1) {
    for (let i = 0; i < scanLimit; i++) {
      const b = blocks[i];
      if (b.isCoverSdt) {
        detectedCoverEndIndex = i + 1;
        continue;
      }
      if (i > 0 && b.hasPageBreakBefore && b.kind !== 'page-break' && b.kind !== 'section-break') {
        if (isFrontMatterDeclarationText(b.previewText)) {
          detectedCoverEndIndex = i;
          continue;
        }
        detectedCoverEndIndex = i;
        resolvedInPass1 = true;
        break;
      }
      if (b.hasExplicitBreakAfter || b.kind === 'page-break' || b.kind === 'section-break') {
        let nextNonEmpty: ParsedBlock | undefined;
        for (let j = i + 1; j < scanLimit; j++) {
          const nb = blocks[j];
          if (nb.kind !== 'page-break' && nb.kind !== 'section-break' && nb.previewText.trim().length > 0) {
            nextNonEmpty = nb;
            break;
          }
        }
        if (nextNonEmpty && isFrontMatterDeclarationText(nextNonEmpty.previewText)) {
          detectedCoverEndIndex = i + 1;
          continue;
        }
        detectedCoverEndIndex = i + 1;
        resolvedInPass1 = true;
        break;
      }
      if (
        b.kind === 'toc' ||
        (isBodyStartText(b.previewText) &&
          !isFrontMatterDeclarationText(b.previewText) &&
          !isCoverLikeText(b.previewText))
      ) {
        detectedCoverEndIndex = i;
        resolvedInPass1 = true;
        break;
      }
    }
  }
  if (!resolvedInPass1 && detectedCoverEndIndex === 0) {
    for (let i = 1; i < scanLimit; i++) {
      const b = blocks[i];
      if (
        b.kind === 'heading' &&
        !/^Title$/i.test(b.pStyleId ?? '') &&
        !isCoverLikeText(b.previewText) &&
        !isFrontMatterDeclarationText(b.previewText)
      ) {
        detectedCoverEndIndex = i;
        break;
      }
    }
  }

  const bodySectPrXml =
    rawBodyChildren.slice().reverse().find((n) => n.localName === 'sectPr')?.rawXml ?? '<w:sectPr/>';

  return {
    rawBytes,
    blocks,
    bodyRawNodes,
    detectedCoverEndIndex,
    commentsMap,
    revisionsMap,
    footnotesMap,
    citationsSidecar,
    mediaAssets,
    stylesMap,
    styleRPrMap,
    docDefaultsPPrXml,
    docDefaultsRPrXml,
    coreProperties,
    headerTextByRId,
    footerTextByRId,
    evenAndOddHeaders,
    bodySectPrXml,
  };
}

/**
 * Extracts Markdown or LaTeX body text & precisely aligned AnnotationItem offsets
 * starting from `coverEndBlockIndex` (blocks before it stay untouched in coverXmlNodes).
 */
export function extractBodyWithCoverIndex(
  bundle: ParsedDocxBundle,
  coverEndBlockIndex: number,
  format: EditorFormat,
): ExtractedDocContent {
  const safeCutoff = Math.max(0, Math.min(bundle.blocks.length, coverEndBlockIndex));
  const coverBlocks = bundle.blocks.slice(0, safeCutoff);
  const bodyBlocks = bundle.blocks.slice(safeCutoff);

  let coverXmlNodes: string[];
  if (safeCutoff === 0) {
    coverXmlNodes = [];
  } else if (bundle.bodyRawNodes && bundle.bodyRawNodes.length > 0) {
    const collected: string[] = [];
    for (const node of bundle.bodyRawNodes) {
      if (node.blockIndex !== undefined && node.blockIndex >= safeCutoff) {
        break;
      }
      collected.push(node.rawXml);
    }
    coverXmlNodes = collected;
  } else {
    coverXmlNodes = coverBlocks.map((b) => b.rawXml);
  }
  const annotationsMap = new Map<string, AnnotationItem>();
  const styleBlocks: DocxBlockStyleEntry[] = [];
  const sectionBreaksSidecar: DocxSectionBreakEntry[] = [];
  const tocBlocks: DocumentTocConfig[] = [];
  let sectionSeq = 1;
  let tocSeq = 1;
  const headingTemplates: Record<number, { styleId: string; pPrXml: string; rPrXml?: string }> = {};
  const bodyCandidateCounts = new Map<
    string,
    { count: number; styleId?: string; pPrXml?: string; rPrXml?: string }
  >();
  let out = '';

  const appendTracked = (
    text: string,
    commentIds: string[],
    revisionId?: string,
  ) => {
    const start = out.length;
    out += text;
    const end = out.length;

    for (const cid of commentIds) {
      const meta = bundle.commentsMap[cid];
      if (!meta) continue;
      const annKey = `comment:${cid}`;
      const existing = annotationsMap.get(annKey);
      if (existing) {
        existing.anchorEnd = end;
        existing.originalText = out.slice(existing.anchorStart, existing.anchorEnd);
      } else {
        annotationsMap.set(annKey, {
          id: annKey,
          type: 'comment',
          author: meta.author,
          date: meta.date,
          commentText: meta.text,
          originalText: text,
          anchorStart: start,
          anchorEnd: end,
          status: 'open',
          replies: [],
        });
      }
    }

    if (revisionId) {
      const rev = bundle.revisionsMap[revisionId];
      if (rev) {
        const annKey = `revision:${revisionId}`;
        const existing = annotationsMap.get(annKey);
        if (existing) {
          existing.anchorEnd = end;
        } else {
          annotationsMap.set(annKey, {
            id: annKey,
            type: 'revision',
            revisionKind: rev.kind,
            author: rev.author,
            date: rev.date,
            originalText: rev.originalText,
            suggestedText: rev.suggestedText,
            anchorStart: start,
            anchorEnd: end,
            status: 'open',
            replies: [],
          });
        }
      }
    }
  };

  const appendPageBreakBlock = (rawXml: string, appendTrailingGap: boolean) => {
    const token = format === 'markdown' ? '<!-- arc:page-break -->' : '\\newpage';
    out += token;
    styleBlocks.push({
      originalBlockText: token,
      plainText: token,
      kind: 'page-break',
      runs: [],
      rawXml,
    });
    if (appendTrailingGap) out += '\n\n';
  };

  const appendSectionBreakBlock = (
    sectPrXml: string,
    breakType: DocxSectionBreakType,
    rawXml: string,
    appendTrailingGap: boolean,
  ) => {
    const secId = `sec-${sectionSeq++}`;
    sectionBreaksSidecar.push({
      id: secId,
      breakType,
      sectPrXml,
    });
    const token =
      format === 'markdown'
        ? `<!-- arc:section-break id="${secId}" type="${breakType}" -->`
        : `% arc:section-break id="${secId}" type="${breakType}"`;
    out += token;
    styleBlocks.push({
      originalBlockText: token,
      plainText: token,
      kind: 'section-break',
      runs: [],
      rawXml,
      sectionId: secId,
      sectionBreakType: breakType,
    });
    if (appendTrailingGap) out += '\n\n';
  };

  const appendTocBlock = (block: ParsedBlock, appendTrailingGap: boolean) => {
    const tocId = `toc-${tocSeq++}`;
    const def = createDefaultTocConfig(tocId, true);
    tocBlocks.push({
      ...def,
      title: '',
      ...(block.tocMinLevel !== undefined ? { minLevel: block.tocMinLevel } : {}),
      ...(block.tocMaxLevel !== undefined ? { maxLevel: block.tocMaxLevel } : {}),
      ...(block.tocShowPageNumbers !== undefined
        ? { showPageNumbers: block.tocShowPageNumbers }
        : {}),
      ...(block.tocHyperlinks !== undefined ? { hyperlinks: block.tocHyperlinks } : {}),
    });
    const token =
      format === 'markdown' ? `<!-- arc:toc id="${tocId}" -->` : `% arc:toc id="${tocId}"`;
    out += token;
    styleBlocks.push({
      originalBlockText: token,
      plainText: token,
      kind: 'toc',
      runs: [],
      rawXml: block.rawXml,
    });
    if (appendTrailingGap) out += '\n\n';
  };

  bodyBlocks.forEach((block, idx) => {
    const hasNext = idx < bodyBlocks.length - 1;
    if (block.kind === 'page-break') {
      appendPageBreakBlock(block.rawXml, hasNext);
      return;
    }
    if (block.kind === 'section-break') {
      appendSectionBreakBlock(
        block.sectionBreakXml ?? '<w:sectPr/>',
        block.sectionBreakType ?? 'nextPage',
        block.rawXml,
        hasNext,
      );
      return;
    }

    if (block.hasPageBreakBefore) {
      appendPageBreakBlock('<w:p><w:r><w:br w:type="page"/></w:r></w:p>', true);
    }

    if (block.kind === 'toc') {
      appendTocBlock(block, hasNext);
      return;
    }

    if (block.kind === 'table' && block.tableRows && block.tableRows.length > 0) {
      let tableBlockText = '';
      if (format === 'markdown') {
        const [header, ...rest] = block.tableRows;
        tableBlockText += `| ${header.join(' | ')} |\n`;
        tableBlockText += `| ${header.map(() => '---').join(' | ')} |\n`;
        for (const r of rest) {
          tableBlockText += `| ${r.join(' | ')} |\n`;
        }
      } else {
        const cols = block.tableRows[0].length;
        tableBlockText += `\\begin{table}[htbp]\n\\centering\n\\begin{tabular}{${'l'.repeat(cols)}}\n\\hline\n`;
        block.tableRows.forEach((r, rIdx) => {
          tableBlockText += `${r.join(' & ')} \\\\\n`;
          if (rIdx === 0) tableBlockText += `\\hline\n`;
        });
        tableBlockText += `\\hline\n\\end{tabular}\n\\end{table}\n`;
      }
      out += tableBlockText;
      styleBlocks.push({
        originalBlockText: tableBlockText.trim(),
        plainText: block.previewText,
        kind: 'table',
        runs: [],
        rawXml: block.rawXml,
      });
      if (hasNext) out += '\n';
      return;
    }

    if (block.segments.length === 0) {
      if (block.hasPageBreakAfter) {
        appendPageBreakBlock('<w:p><w:r><w:br w:type="page"/></w:r></w:p>', hasNext);
      } else if (block.sectionBreakXml) {
        appendSectionBreakBlock(
          block.sectionBreakXml,
          block.sectionBreakType ?? 'nextPage',
          `<w:p><w:pPr>${block.sectionBreakXml}</w:pPr></w:p>`,
          hasNext,
        );
      }
      return;
    }

    const blockStartOffset = out.length;
    if (block.kind === 'heading' && block.headingLevel) {
      if (format === 'markdown') {
        out += `${'#'.repeat(block.headingLevel)} `;
      } else {
        const cmd =
          block.headingLevel === 1
            ? 'section'
            : block.headingLevel === 2
              ? 'subsection'
              : 'subsubsection';
        out += `\\${cmd}{`;
      }
    }

    const plainStartOffset = out.length;
    const runs: DocxStyledRun[] = [];
    for (const seg of block.segments) {
      appendTracked(seg.text, seg.commentIds, seg.revisionId);
      if (seg.text !== INSERTION_ANCHOR_TOKEN) {
        const prevRun = runs[runs.length - 1];
        if (prevRun && prevRun.rPrXml === seg.rPrXml) {
          prevRun.text += seg.text;
        } else {
          runs.push({ text: seg.text, rPrXml: seg.rPrXml });
        }
      }
    }
    const plainText = out.slice(plainStartOffset).replaceAll(INSERTION_ANCHOR_TOKEN, '').trim();

    if (block.kind === 'heading' && block.headingLevel && format === 'latex') {
      out += '}';
    }
    const originalBlockText = out
      .slice(blockStartOffset)
      .replaceAll(INSERTION_ANCHOR_TOKEN, '')
      .trim();

    const entryKind: DocxBlockStyleEntry['kind'] =
      block.kind === 'heading' && block.headingLevel ? 'heading' : 'paragraph';

    styleBlocks.push({
      originalBlockText,
      plainText,
      kind: entryKind,
      headingLevel: block.headingLevel,
      pStyleId: block.pStyleId,
      pPrXml: block.pPrXml,
      dominantRPrXml: block.dominantRPrXml,
      runs,
      rawXml: block.bodyRawXml ?? block.rawXml,
      hasReviewMarkup: block.hasReviewMarkup,
    });

    if (entryKind === 'heading' && block.headingLevel && !headingTemplates[block.headingLevel]) {
      headingTemplates[block.headingLevel] = {
        styleId: block.pStyleId ?? `Heading${block.headingLevel}`,
        pPrXml: block.pPrXml ?? `<w:pPr><w:pStyle w:val="Heading${block.headingLevel}"/></w:pPr>`,
        rPrXml: block.dominantRPrXml,
      };
    } else if (entryKind === 'paragraph' && !/<(?:w:)?numPr\b/.test(block.pPrXml ?? '')) {
      const key = `${block.pStyleId ?? ''}::${block.pPrXml ?? ''}::${block.dominantRPrXml ?? ''}`;
      const existing = bodyCandidateCounts.get(key);
      if (existing) existing.count += 1;
      else {
        bodyCandidateCounts.set(key, {
          count: 1,
          styleId: block.pStyleId,
          pPrXml: block.pPrXml,
          rPrXml: block.dominantRPrXml,
        });
      }
    }

    if (block.hasPageBreakAfter || block.sectionBreakXml || hasNext) {
      out += '\n\n';
    }
    if (block.hasPageBreakAfter) {
      appendPageBreakBlock('<w:p><w:r><w:br w:type="page"/></w:r></w:p>', Boolean(block.sectionBreakXml) || hasNext);
    }
    if (block.sectionBreakXml) {
      appendSectionBreakBlock(
        block.sectionBreakXml,
        block.sectionBreakType ?? 'nextPage',
        `<w:p><w:pPr>${block.sectionBreakXml}</w:pPr></w:p>`,
        hasNext,
      );
    }
  });

  const stylesMap = bundle.stylesMap ?? {};
  const styleRPrMap = bundle.styleRPrMap ?? {};

  // Fill missing heading templates from stylesMap (so user-defined heading styles apply to new headings too)
  for (let lvl = 1; lvl <= 6; lvl++) {
    if (headingTemplates[lvl]) continue;
    const found = Object.values(stylesMap).find(
      (s) =>
        s.type === 'paragraph' &&
        (s.outlineLvl === lvl - 1 ||
          matchHeadingNameOrId(s.name) === lvl ||
          matchHeadingNameOrId(s.styleId) === lvl),
    );
    if (found) {
      headingTemplates[lvl] = {
        styleId: found.styleId,
        pPrXml: `<w:pPr><w:pStyle w:val="${found.styleId}"/></w:pPr>`,
        rPrXml: styleRPrMap[found.styleId],
      };
    }
  }

  let bodyTemplate: DocxStyleSidecar['bodyTemplate'];
  let bestBodyCount = 0;
  for (const cand of bodyCandidateCounts.values()) {
    if (cand.count > bestBodyCount && (cand.pPrXml || cand.rPrXml)) {
      bestBodyCount = cand.count;
      bodyTemplate = {
        styleId: cand.styleId,
        pPrXml: cand.pPrXml,
        rPrXml: cand.rPrXml,
      };
    }
  }
  if (!bodyTemplate) {
    const defaultPara = Object.values(stylesMap).find(
      (s) => s.type === 'paragraph' && s.isDefault,
    );
    if (defaultPara) {
      bodyTemplate = {
        styleId: defaultPara.styleId,
        pPrXml: `<w:pPr><w:pStyle w:val="${defaultPara.styleId}"/></w:pPr>`,
        rPrXml: styleRPrMap[defaultPara.styleId],
      };
    }
  }

  // Append footnotes block if any referenced
  const fnEntries = Object.entries(bundle.footnotesMap);
  if (fnEntries.length > 0) {
    out += '\n\n';
    for (const [k, v] of fnEntries) {
      const id = k.split(':')[1];
      if (format === 'markdown') {
        out += `[^fn${id}]: ${v}\n`;
      } else {
        out += `% [Footnote ${id}]: ${v}\n`;
      }
    }
  }

  const layoutSections: DocumentSectionConfig[] = [];
  const parseOpts = {
    headerTextByRId: bundle.headerTextByRId,
    footerTextByRId: bundle.footerTextByRId,
    evenAndOddHeaders: bundle.evenAndOddHeaders,
  };
  const firstSectXml =
    sectionBreaksSidecar.length > 0
      ? sectionBreaksSidecar[0].sectPrXml
      : (bundle.bodySectPrXml ?? '<w:sectPr/>');
  layoutSections.push(
    parseSectPrToSectionConfig(firstSectXml, DEFAULT_SECTION_ID, {
      ...parseOpts,
      isFirstSection: true,
    }),
  );
  for (let i = 0; i < sectionBreaksSidecar.length; i++) {
    const sb = sectionBreaksSidecar[i];
    const targetSectXml =
      i + 1 < sectionBreaksSidecar.length
        ? sectionBreaksSidecar[i + 1].sectPrXml
        : (bundle.bodySectPrXml ?? '<w:sectPr/>');
    const parsed = parseSectPrToSectionConfig(targetSectXml, sb.id, {
      ...parseOpts,
      isFirstSection: false,
    });
    layoutSections.push({
      ...parsed,
      breakType: sb.breakType,
    });
  }

  return {
    format,
    text: out.trimEnd(),
    annotations: Array.from(annotationsMap.values()).sort((a, b) => a.anchorStart - b.anchorStart),
    coverXmlNodes,
    coverBlockCount: safeCutoff,
    citationsSidecar: bundle.citationsSidecar,
    sectionBreaksSidecar,
    layoutSidecar: {
      sections: layoutSections,
      tocBlocks,
    },
    styleSidecar: {
      stylesMap,
      headingTemplates,
      bodyTemplate,
      blocks: styleBlocks,
    },
    mediaAssets: bundle.mediaAssets,
    coreProperties: bundle.coreProperties,
  };
}
