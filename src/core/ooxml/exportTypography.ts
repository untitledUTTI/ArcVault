import JSZip from 'jszip';
import {
  DOMParser,
  XMLSerializer,
  type Element as XmlElement,
  type Node as XmlNode,
} from '@xmldom/xmldom';
import type {
  DocxStyleSidecar,
  EditorFormat,
  ExportPaperLanguage,
  ResolvedPaperLanguage,
  WordParagraphRoleKey,
  WordTemplateConfig,
} from '../../types/archive';
import { classifyEditedBlock, normalizeBodyLines } from './tableQuoteEngine';
import { resolveExportSemanticRoles } from './templateEngine';

const W_NS = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const M_NS = 'http://schemas.openxmlformats.org/officeDocument/2006/math';
const R_NS = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const WP_NS = 'http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing';
const A_NS = 'http://schemas.openxmlformats.org/drawingml/2006/main';
const PIC_NS = 'http://schemas.openxmlformats.org/drawingml/2006/picture';
const V_NS = 'urn:schemas-microsoft-com:vml';
const MC_NS = 'http://schemas.openxmlformats.org/markup-compatibility/2006';
const W14_NS = 'http://schemas.microsoft.com/office/word/2010/wordml';

// ECMA-376 CT_RPr child element sequence
export const RPR_CHILD_ORDER = [
  'rStyle',
  'rFonts',
  'b',
  'bCs',
  'i',
  'iCs',
  'caps',
  'smallCaps',
  'strike',
  'dstrike',
  'outline',
  'shadow',
  'emboss',
  'imprint',
  'noProof',
  'snapToGrid',
  'vanish',
  'webHidden',
  'color',
  'spacing',
  'w',
  'kern',
  'position',
  'sz',
  'szCs',
  'highlight',
  'u',
  'effect',
  'bdr',
  'shd',
  'fitText',
  'vertAlign',
  'rtl',
  'cs',
  'em',
  'lang',
];

const EXCLUDED_MAIN_BODY_ROLES = new Set<WordParagraphRoleKey>([
  'zhAbstractTitle',
  'zhAbstractBody',
  'zhAbstractKeywords',
  'enAbstractTitle',
  'enAbstractBody',
  'enAbstractKeywords',
  'refAckTitle',
  'refBody',
]);

// Matches Latin-1 accented letters (excluding × U+00D7 and ÷ U+00F7), Latin Extended-A/B,
// Latin Extended Additional, and keeps NFD base+combining marks atomic in one run.
const DIACRITIC_LATIN_CLUSTER_RE =
  /[A-Za-z\u00C0-\u00D6\u00D8-\u00F6\u00F8-\u024F\u1E00-\u1EFF][\u0300-\u036F]+|[\u00C0-\u00D6\u00D8-\u00F6\u00F8-\u024F\u1E00-\u1EFF]/g;

const DIACRITIC_LATIN_TEST_RE =
  /[A-Za-z\u00C0-\u00D6\u00D8-\u00F6\u00F8-\u024F\u1E00-\u1EFF][\u0300-\u036F]|[\u00C0-\u00D6\u00D8-\u00F6\u00F8-\u024F\u1E00-\u1EFF]/;

const CURLY_QUOTE_CHAR_RE = /[‘’“”]/;
const ANY_QUOTE_TEST_RE = /['"‘’“”＇＂]/;

const SKIP_XML_CONTAINER_NAMES = new Set([
  'oMath',
  'oMathPara',
  'drawing',
  'pict',
  'del',
  'instrText',
  'delInstrText',
]);

function escapeXml(str: string): string {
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

function getWAttr(el: XmlElement | null | undefined, name: string): string {
  if (!el) return '';
  return el.getAttribute(`w:${name}`) || el.getAttribute(name) || '';
}

function childElements(node: XmlNode): XmlElement[] {
  const out: XmlElement[] = [];
  for (let i = 0; i < node.childNodes.length; i++) {
    const ch = node.childNodes[i];
    if (ch.nodeType === 1) out.push(ch as XmlElement);
  }
  return out;
}

function stripMarkupForLangDetection(raw: string, format: EditorFormat): string {
  let s = raw
    .replace(/\$\$[\s\S]*?\$\$/g, ' ')
    .replace(/\$[^$\n]+\$/g, ' ')
    .replace(/\[@(?:zotero|endnote):\d{3}\]/g, ' ')
    .replace(/\[\^fn\d+\]/g, ' ')
    .replace(/<!--[\s\S]*?-->/g, ' ');
  if (format === 'latex') {
    s = s.replace(/\\[a-zA-Z]+(?:\*?)/g, ' ');
  }
  return s.replace(/[`#*~>|]/g, ' ');
}

export function detectPaperLanguage(
  bodyText: string,
  format: EditorFormat,
): ResolvedPaperLanguage {
  const rawBlocks = normalizeBodyLines(bodyText);
  const parsedBlocks: Array<{ kind: string; content: string; headingLevel?: number }> = [];
  for (const raw of rawBlocks) {
    const pb = classifyEditedBlock(raw, format);
    if (pb) parsedBlocks.push(pb);
  }

  let sampleText = '';
  if (parsedBlocks.length > 0) {
    const roles = resolveExportSemanticRoles(parsedBlocks);
    const mainBodyParts: string[] = [];
    const nonRefParts: string[] = [];
    for (let i = 0; i < parsedBlocks.length; i++) {
      const blk = parsedBlocks[i];
      if (blk.kind !== 'paragraph' && blk.kind !== 'heading' && blk.kind !== 'table') continue;
      const role = roles[i];
      if (role !== 'refBody') nonRefParts.push(blk.content);
      if (!role || !EXCLUDED_MAIN_BODY_ROLES.has(role)) {
        mainBodyParts.push(blk.content);
      }
    }
    sampleText =
      mainBodyParts.join('\n').trim() || nonRefParts.join('\n').trim() || bodyText;
  } else {
    sampleText = bodyText;
  }

  const cleaned = stripMarkupForLangDetection(sampleText, format);
  const cjkChars = (cleaned.match(/[\u3400-\u4DBF\u4E00-\u9FFF]/g) ?? []).length;
  const latinWords = (
    cleaned.match(/[A-Za-z\u00C0-\u024F\u1E00-\u1EFF]+/g) ?? []
  ).length;

  if (latinWords === 0 && cjkChars === 0) return 'zh';
  return cjkChars >= latinWords ? 'zh' : 'en';
}

export function resolveEffectivePaperLanguage(
  pref: ExportPaperLanguage | undefined,
  bodyText: string,
  format: EditorFormat,
): ResolvedPaperLanguage {
  if (pref === 'zh' || pref === 'en') return pref;
  return detectPaperLanguage(bodyText, format);
}

export function resolveBlockQuoteLanguage(
  paperLang: ResolvedPaperLanguage,
  semanticRole?: WordParagraphRoleKey,
): ResolvedPaperLanguage | undefined {
  if (
    semanticRole === 'zhAbstractTitle' ||
    semanticRole === 'zhAbstractBody' ||
    semanticRole === 'zhAbstractKeywords'
  ) {
    return 'zh';
  }
  if (
    semanticRole === 'enAbstractTitle' ||
    semanticRole === 'enAbstractBody' ||
    semanticRole === 'enAbstractKeywords'
  ) {
    return 'en';
  }
  if (semanticRole === 'refBody') {
    return undefined;
  }
  return paperLang;
}

const OPEN_PREV_CHARS_RE = /[\s([{\u3008\u300A\u300C\u300E\u3010\uFF08\u2014\u2013\-\/‘'“"]/;
const SINGLE_OPEN_PREV_CHARS_RE = /[\s([{\u201C\u2014\u2013\-\/“\u3008\u300A\u300C\u300E\u3010\uFF08]/;
const CLOSE_NEXT_CHARS_RE =
  /[\s.,;:!?)\]}\u3001\u3002\uFF0C\uFF0E\uFF1B\uFF1A\uFF01\uFF1F\u3009\u300B\u300D\u300F\u3011\uFF09”’]/;
const LATIN_OR_DIGIT_RE = /[A-Za-z\u00C0-\u024F\u1E00-\u1EFF0-9]/;
const LATIN_LETTER_RE = /[A-Za-z\u00C0-\u024F\u1E00-\u1EFF]/;

function preprocessLatexTexQuotes(text: string): string {
  // Replace LaTeX `` and '' outside command names like \cmd
  let out = '';
  let i = 0;
  while (i < text.length) {
    if (text[i] === '\\' && i + 1 < text.length && /[a-zA-Z]/.test(text[i + 1])) {
      let j = i + 1;
      while (j < text.length && /[a-zA-Z]/.test(text[j])) j++;
      out += text.slice(i, j);
      i = j;
      continue;
    }
    if (text[i] === '`' && text[i + 1] === '`') {
      out += '“';
      i += 2;
      continue;
    }
    if (text[i] === "'" && text[i + 1] === "'") {
      out += '”';
      i += 2;
      continue;
    }
    out += text[i];
    i += 1;
  }
  return out;
}

interface SubSpan {
  segIdx: number;
  text: string;
  active: boolean;
}

export function normalizeSmartQuotesAcrossSegments(
  segments: Array<{ text: string; convertible: boolean }>,
  format?: EditorFormat,
): string[] {
  const spans: SubSpan[] = [];
  for (let segIdx = 0; segIdx < segments.length; segIdx++) {
    const seg = segments[segIdx];
    if (!seg.convertible) {
      spans.push({ segIdx, text: seg.text, active: false });
      continue;
    }
    const protectedRe =
      format === 'markdown'
        ? /(`[^`\n]+`|\$\$[\s\S]*?\$\$|\$[^$\n]+\$|\[@(?:zotero|endnote):\d{3}\]|\[\^fn\d+\])/g
        : /(\$\$[\s\S]*?\$\$|\$[^$\n]+\$|\[@(?:zotero|endnote):\d{3}\]|\[\^fn\d+\])/g;
    let last = 0;
    for (const m of seg.text.matchAll(protectedRe)) {
      const idx = m.index ?? 0;
      if (idx > last) {
        const rawSlice = seg.text.slice(last, idx);
        spans.push({
          segIdx,
          text: format === 'latex' ? preprocessLatexTexQuotes(rawSlice) : rawSlice,
          active: true,
        });
      }
      spans.push({ segIdx, text: m[0], active: false });
      last = idx + m[0].length;
    }
    if (last < seg.text.length) {
      const rawSlice = seg.text.slice(last);
      spans.push({
        segIdx,
        text: format === 'latex' ? preprocessLatexTexQuotes(rawSlice) : rawSlice,
        active: true,
      });
    }
  }

  // Build flat stream of active spans so lookbehind/lookahead works across inline format boundaries
  const activeIndices: number[] = [];
  let flat = '';
  const spanOffsets: Array<{ start: number; end: number }> = [];
  for (let s = 0; s < spans.length; s++) {
    if (!spans[s].active) continue;
    const start = flat.length;
    flat += spans[s].text;
    const end = flat.length;
    activeIndices.push(s);
    spanOffsets.push({ start, end });
  }

  if (flat.length > 0 && ANY_QUOTE_TEST_RE.test(flat)) {
    let doubleOpen = false;
    let singleOpen = false;
    const outChars = new Array<string>(flat.length);

    for (let i = 0; i < flat.length; i++) {
      const ch = flat[i];
      const prev = i > 0 ? flat[i - 1] : '';
      const next = i + 1 < flat.length ? flat[i + 1] : '';

      if (ch === '“') {
        doubleOpen = true;
        outChars[i] = ch;
        continue;
      }
      if (ch === '”') {
        doubleOpen = false;
        outChars[i] = ch;
        continue;
      }
      if (ch === '‘') {
        singleOpen = true;
        outChars[i] = ch;
        continue;
      }
      if (ch === '’') {
        const isMidWordApostrophe =
          LATIN_OR_DIGIT_RE.test(prev) && LATIN_LETTER_RE.test(next);
        if (!isMidWordApostrophe) {
          singleOpen = false;
        }
        outChars[i] = ch;
        continue;
      }

      if (ch === '"' || ch === '＂') {
        const atStartOrOpenPrev = i === 0 || OPEN_PREV_CHARS_RE.test(prev);
        const nextIsWsOrEnd = i + 1 >= flat.length || /\s/.test(next);
        const nextIsClose = i + 1 >= flat.length || CLOSE_NEXT_CHARS_RE.test(next);

        if (atStartOrOpenPrev && !nextIsWsOrEnd) {
          doubleOpen = true;
          outChars[i] = '“';
        } else if (nextIsClose) {
          doubleOpen = false;
          outChars[i] = '”';
        } else {
          doubleOpen = !doubleOpen;
          outChars[i] = doubleOpen ? '“' : '”';
        }
        continue;
      }

      if (ch === "'" || ch === '＇') {
        // Contraction/possessive: don't, O'Brien, 1990's -> always right curly quote
        if (LATIN_OR_DIGIT_RE.test(prev) && LATIN_LETTER_RE.test(next)) {
          outChars[i] = '’';
          continue;
        }
        // Year/decade elision: '90s -> right curly quote
        if (/^\d{2}s?\b/.test(flat.slice(i + 1)) && (i === 0 || /\s/.test(prev))) {
          outChars[i] = '’';
          continue;
        }
        const nextIsWsOrEnd = i + 1 >= flat.length || /\s/.test(next);
        const nextIsClose = i + 1 >= flat.length || CLOSE_NEXT_CHARS_RE.test(next);

        if (LATIN_OR_DIGIT_RE.test(prev) && nextIsClose) {
          singleOpen = false;
          outChars[i] = '’';
          continue;
        }
        if ((i === 0 || SINGLE_OPEN_PREV_CHARS_RE.test(prev)) && !nextIsWsOrEnd) {
          singleOpen = true;
          outChars[i] = '‘';
        } else if (nextIsClose) {
          singleOpen = false;
          outChars[i] = '’';
        } else {
          singleOpen = !singleOpen;
          outChars[i] = singleOpen ? '‘' : '’';
        }
        continue;
      }

      outChars[i] = ch;
    }

    const normalizedFlat = outChars.join('');
    for (let k = 0; k < activeIndices.length; k++) {
      const spanIdx = activeIndices[k];
      const { start, end } = spanOffsets[k];
      spans[spanIdx].text = normalizedFlat.slice(start, end);
    }
  }

  const results = new Array<string>(segments.length).fill('');
  for (const sp of spans) {
    results[sp.segIdx] += sp.text;
  }
  return results;
}

export function normalizeSmartQuotes(text: string, format?: EditorFormat): string {
  return normalizeSmartQuotesAcrossSegments([{ text, convertible: true }], format)[0] ?? text;
}

interface ThemeFontMap {
  majorLatin?: string;
  minorLatin?: string;
  majorEa?: string;
  minorEa?: string;
}

function extractFontFromThemeGroup(groupEl: XmlElement | undefined): {
  latin?: string;
  ea?: string;
} {
  if (!groupEl) return {};
  let latin: string | undefined;
  let ea: string | undefined;
  let hansFallback: string | undefined;
  for (const ch of childElements(groupEl)) {
    const ln = localName(ch);
    const tf = ch.getAttribute('typeface') || '';
    if (!tf) continue;
    if (ln === 'latin' && !latin) latin = tf;
    else if (ln === 'ea' && !ea) ea = tf;
    else if (ln === 'font' && ch.getAttribute('script') === 'Hans' && !hansFallback) {
      hansFallback = tf;
    }
  }
  return { latin, ea: ea || hansFallback };
}

function parseThemeFonts(themeXml?: string): ThemeFontMap {
  if (!themeXml) return {};
  try {
    const parser = new DOMParser();
    const dom = parser.parseFromString(themeXml, 'application/xml');
    const all = dom.getElementsByTagName('*');
    let majorEl: XmlElement | undefined;
    let minorEl: XmlElement | undefined;
    for (let i = 0; i < all.length; i++) {
      const el = all[i];
      const ln = localName(el);
      if (ln === 'majorFont' && !majorEl) majorEl = el;
      else if (ln === 'minorFont' && !minorEl) minorEl = el;
    }
    const major = extractFontFromThemeGroup(majorEl);
    const minor = extractFontFromThemeGroup(minorEl);
    return {
      majorLatin: major.latin,
      majorEa: major.ea,
      minorLatin: minor.latin,
      minorEa: minor.ea,
    };
  } catch {
    return {};
  }
}

function resolveThemeFontRef(themeRef: string, theme: ThemeFontMap): string | undefined {
  if (!themeRef) return undefined;
  if (themeRef === 'majorHAnsi' || themeRef === 'majorAscii') return theme.majorLatin;
  if (themeRef === 'minorHAnsi' || themeRef === 'minorAscii') return theme.minorLatin;
  if (themeRef === 'majorEastAsia') return theme.majorEa;
  if (themeRef === 'minorEastAsia') return theme.minorEa;
  return undefined;
}

function extractFontsFromRPrElement(
  rPrEl: XmlElement | undefined,
  theme: ThemeFontMap,
): { western?: string; eastAsia?: string } {
  if (!rPrEl) return {};
  const rFonts = childElements(rPrEl).find((c) => localName(c) === 'rFonts');
  if (!rFonts) return {};
  const ascii = getWAttr(rFonts, 'ascii');
  const hAnsi = getWAttr(rFonts, 'hAnsi');
  const asciiTheme = getWAttr(rFonts, 'asciiTheme');
  const hAnsiTheme = getWAttr(rFonts, 'hAnsiTheme');
  const eastAsia = getWAttr(rFonts, 'eastAsia');
  const eastAsiaTheme = getWAttr(rFonts, 'eastAsiaTheme');

  const western =
    ascii ||
    hAnsi ||
    resolveThemeFontRef(asciiTheme, theme) ||
    resolveThemeFontRef(hAnsiTheme, theme) ||
    undefined;
  const ea = eastAsia || resolveThemeFontRef(eastAsiaTheme, theme) || undefined;
  return { western, eastAsia: ea };
}

function extractFontsFromRPrXml(
  rPrXml: string | undefined,
  theme: ThemeFontMap,
): { western?: string; eastAsia?: string } {
  if (!rPrXml) return {};
  try {
    const parser = new DOMParser();
    const wrapped = rPrXml.includes('xmlns:w=')
      ? rPrXml
      : rPrXml.replace(/^<w:rPr\b/, `<w:rPr xmlns:w="${W_NS}"`);
    const dom = parser.parseFromString(wrapped, 'application/xml');
    return extractFontsFromRPrElement(dom.documentElement ?? undefined, theme);
  } catch {
    return {};
  }
}

export async function resolveBodyTypographyFonts(
  zip: JSZip,
  wordTemplate?: WordTemplateConfig,
  styleSidecar?: DocxStyleSidecar,
): Promise<{ westernFont: string; eastAsiaFont?: string }> {
  const stylesXml = await zip.file('word/styles.xml')?.async('string');
  const themeXml = await zip.file('word/theme/theme1.xml')?.async('string');
  const theme = parseThemeFonts(themeXml);

  let westernFont: string | undefined;
  let eastAsiaFont: string | undefined;

  const bodySpec = wordTemplate?.roleStyles.bodyIndent ?? wordTemplate?.roleStyles.body;
  if (bodySpec) {
    westernFont = bodySpec.fontAscii || bodySpec.fontHAnsi;
    eastAsiaFont = bodySpec.fontEastAsia;
    if ((!westernFont || !eastAsiaFont) && bodySpec.rawRPrXml) {
      const fromRaw = extractFontsFromRPrXml(bodySpec.rawRPrXml, theme);
      if (!westernFont) westernFont = fromRaw.western;
      if (!eastAsiaFont) eastAsiaFont = fromRaw.eastAsia;
    }
  }

  // Inspect target zip's word/styles.xml (+ theme1.xml) if needed
  if ((!westernFont || !eastAsiaFont) && stylesXml) {
    try {
      const parser = new DOMParser();
      const sDom = parser.parseFromString(stylesXml, 'application/xml');
      const root = sDom.documentElement;
      if (root) {
        const styleById = new Map<string, XmlElement>();
        let defaultParaStyleId: string | undefined;
        let docDefaultsRPrEl: XmlElement | undefined;

        for (const ch of childElements(root)) {
          const ln = localName(ch);
          if (ln === 'docDefaults') {
            const rPrDefault = childElements(ch).find((c) => localName(c) === 'rPrDefault');
            if (rPrDefault) {
              docDefaultsRPrEl = childElements(rPrDefault).find((c) => localName(c) === 'rPr');
            }
          } else if (ln === 'style') {
            const sid = getWAttr(ch, 'styleId');
            if (!sid) continue;
            styleById.set(sid, ch);
            const stype = getWAttr(ch, 'type');
            const isDef = getWAttr(ch, 'default');
            if ((!stype || stype === 'paragraph') && (isDef === '1' || isDef === 'true')) {
              defaultParaStyleId = sid;
            }
          }
        }

        const walkStyleChain = (startId: string | undefined) => {
          let cur = startId;
          const visited = new Set<string>();
          for (let hop = 0; hop < 12 && cur && !visited.has(cur); hop++) {
            visited.add(cur);
            const stEl = styleById.get(cur);
            if (!stEl) break;
            const rPrEl = childElements(stEl).find((c) => localName(c) === 'rPr');
            const found = extractFontsFromRPrElement(rPrEl, theme);
            if (!westernFont && found.western) westernFont = found.western;
            if (!eastAsiaFont && found.eastAsia) eastAsiaFont = found.eastAsia;
            if (westernFont && eastAsiaFont) return;
            const basedOnEl = childElements(stEl).find((c) => localName(c) === 'basedOn');
            cur = getWAttr(basedOnEl, 'val') || undefined;
          }
        };

        const candidateStartId =
          bodySpec?.styleId ??
          (!wordTemplate ? styleSidecar?.bodyTemplate?.styleId : undefined);
        if (candidateStartId) walkStyleChain(candidateStartId);
        if (!westernFont || !eastAsiaFont) {
          walkStyleChain('Normal');
        }
        if ((!westernFont || !eastAsiaFont) && defaultParaStyleId) {
          walkStyleChain(defaultParaStyleId);
        }
        if ((!westernFont || !eastAsiaFont) && docDefaultsRPrEl) {
          const found = extractFontsFromRPrElement(docDefaultsRPrEl, theme);
          if (!westernFont && found.western) westernFont = found.western;
          if (!eastAsiaFont && found.eastAsia) eastAsiaFont = found.eastAsia;
        }
      }
    } catch {
      // ignore malformed styles.xml
    }
  }

  // Fallback to theme minor fonts if styles.xml referenced nothing
  if (!westernFont && theme.minorLatin) {
    westernFont = theme.minorLatin;
  }

  // When no Word template is active, check styleSidecar.bodyTemplate.rPrXml
  if (!wordTemplate && (!westernFont || !eastAsiaFont) && styleSidecar?.bodyTemplate?.rPrXml) {
    const fromSidecar = extractFontsFromRPrXml(styleSidecar.bodyTemplate.rPrXml, theme);
    if (!westernFont && fromSidecar.western) westernFont = fromSidecar.western;
    if (!eastAsiaFont && fromSidecar.eastAsia) eastAsiaFont = fromSidecar.eastAsia;
  }

  return {
    westernFont: westernFont || 'Times New Roman',
    ...(eastAsiaFont ? { eastAsiaFont } : {}),
  };
}

export function extractRunWesternFont(rPrXml?: string): string | undefined {
  if (!rPrXml) return undefined;
  try {
    const parser = new DOMParser();
    const wrapped = rPrXml.includes('xmlns:w=')
      ? rPrXml
      : rPrXml.replace(/^<w:rPr\b/, `<w:rPr xmlns:w="${W_NS}"`);
    const dom = parser.parseFromString(wrapped, 'application/xml');
    const root = dom.documentElement;
    if (!root) return undefined;
    const rFonts = childElements(root).find((c) => localName(c) === 'rFonts');
    if (!rFonts) return undefined;
    return getWAttr(rFonts, 'ascii') || getWAttr(rFonts, 'hAnsi') || undefined;
  } catch {
    return undefined;
  }
}

function mutateAndSortRPrXml(
  baseRPrXml: string | undefined,
  mutator: (doc: ReturnType<DOMParser['parseFromString']>, rPrEl: XmlElement, children: XmlElement[]) => void,
): string {
  let inner = '';
  if (baseRPrXml) {
    const m = baseRPrXml.match(/^<w:rPr(?:\s[^>]*)?>([\s\S]*)<\/w:rPr>$/);
    if (m) inner = m[1];
  }
  const parser = new DOMParser();
  const serializer = new XMLSerializer();
  const doc = parser.parseFromString(`<w:rPr xmlns:w="${W_NS}">${inner}</w:rPr>`, 'application/xml');
  const rPrEl = doc.documentElement;
  if (!rPrEl || localName(rPrEl) !== 'rPr') {
    return baseRPrXml ?? '';
  }

  const children = childElements(rPrEl);
  mutator(doc, rPrEl, children);

  const indexed = children.map((el, origIdx) => {
    const orderIdx = RPR_CHILD_ORDER.indexOf(localName(el));
    return { el, origIdx, orderIdx: orderIdx === -1 ? RPR_CHILD_ORDER.length : orderIdx };
  });
  indexed.sort((a, b) => (a.orderIdx !== b.orderIdx ? a.orderIdx - b.orderIdx : a.origIdx - b.origIdx));

  const sortedInner = indexed
    .map(({ el }) =>
      serializer
        .serializeToString(el)
        .replace(/\s+xmlns:w="http:\/\/schemas\.openxmlformats\.org\/wordprocessingml\/2006\/main"/g, ''),
    )
    .join('');

  return sortedInner ? `<w:rPr>${sortedInner}</w:rPr>` : '';
}

function removeAttrVariants(el: XmlElement, names: string[]): void {
  for (const name of names) {
    if (el.hasAttribute(`w:${name}`)) el.removeAttribute(`w:${name}`);
    if (el.hasAttribute(name)) el.removeAttribute(name);
  }
}

function setWAttr(el: XmlElement, name: string, value: string): void {
  if (el.hasAttribute(name) && !el.hasAttribute(`w:${name}`)) {
    el.removeAttribute(name);
  }
  el.setAttribute(`w:${name}`, value);
}

export function applyWesternFontLockToRPr(
  baseRPrXml: string | undefined,
  westernFont: string,
): string {
  try {
    return mutateAndSortRPrXml(baseRPrXml, (doc, _rPrEl, children) => {
      let rFontsEl = children.find((c) => localName(c) === 'rFonts');
      if (!rFontsEl) {
        rFontsEl = doc.createElementNS(W_NS, 'w:rFonts');
        children.push(rFontsEl);
      }
      removeAttrVariants(rFontsEl, [
        'asciiTheme',
        'hAnsiTheme',
        'eastAsiaTheme',
        'cstheme',
        'csTheme',
      ]);
      setWAttr(rFontsEl, 'ascii', westernFont);
      setWAttr(rFontsEl, 'hAnsi', westernFont);
      setWAttr(rFontsEl, 'eastAsia', westernFont);
      setWAttr(rFontsEl, 'cs', westernFont);
      setWAttr(rFontsEl, 'hint', 'default');

      let langEl = children.find((c) => localName(c) === 'lang');
      if (!langEl) {
        langEl = doc.createElementNS(W_NS, 'w:lang');
        children.push(langEl);
      }
      setWAttr(langEl, 'val', 'en-US');
      setWAttr(langEl, 'eastAsia', 'en-US');
    });
  } catch {
    const safeFont = escapeXml(westernFont);
    return `<w:rPr><w:rFonts w:ascii="${safeFont}" w:hAnsi="${safeFont}" w:eastAsia="${safeFont}" w:cs="${safeFont}" w:hint="default"/><w:lang w:val="en-US" w:eastAsia="en-US"/></w:rPr>`;
  }
}

export function applyEastAsiaQuoteHintToRPr(
  baseRPrXml: string | undefined,
  eastAsiaFont?: string,
): string {
  try {
    return mutateAndSortRPrXml(baseRPrXml, (doc, _rPrEl, children) => {
      let rFontsEl = children.find((c) => localName(c) === 'rFonts');
      if (!rFontsEl) {
        rFontsEl = doc.createElementNS(W_NS, 'w:rFonts');
        children.push(rFontsEl);
      }
      setWAttr(rFontsEl, 'hint', 'eastAsia');
      if (eastAsiaFont && !getWAttr(rFontsEl, 'eastAsia')) {
        removeAttrVariants(rFontsEl, ['eastAsiaTheme']);
        setWAttr(rFontsEl, 'eastAsia', eastAsiaFont);
      }

      let langEl = children.find((c) => localName(c) === 'lang');
      if (!langEl) {
        langEl = doc.createElementNS(W_NS, 'w:lang');
        children.push(langEl);
      }
      if (!getWAttr(langEl, 'val')) {
        setWAttr(langEl, 'val', 'en-US');
      }
      setWAttr(langEl, 'eastAsia', 'zh-CN');
    });
  } catch {
    const eaAttr = eastAsiaFont ? ` w:eastAsia="${escapeXml(eastAsiaFont)}"` : '';
    return `<w:rPr><w:rFonts w:hint="eastAsia"${eaAttr}/><w:lang w:val="en-US" w:eastAsia="zh-CN"/></w:rPr>`;
  }
}

export interface RunTypographyOptions {
  quoteLang?: ResolvedPaperLanguage;
  quoteWesternFont: string;
  quoteEastAsiaFont?: string;
  diacriticWesternFont: string;
  preferRunWesternForQuotes?: boolean;
  preferRunWesternForDiacritics?: boolean;
}

interface TextCluster {
  text: string;
  kind: 'normal' | 'quote' | 'diacritic';
}

function splitTypographyClusters(text: string): TextCluster[] {
  const clusters: TextCluster[] = [];
  let idx = 0;

  while (idx < text.length) {
    const ch = text[idx];
    if (CURLY_QUOTE_CHAR_RE.test(ch)) {
      clusters.push({ text: ch, kind: 'quote' });
      idx += 1;
      continue;
    }

    DIACRITIC_LATIN_CLUSTER_RE.lastIndex = idx;
    const m = DIACRITIC_LATIN_CLUSTER_RE.exec(text);
    if (m && m.index === idx) {
      clusters.push({ text: m[0], kind: 'diacritic' });
      idx += m[0].length;
      continue;
    }

    // Scan forward until next quote or diacritic cluster
    let nextSpecial = text.length;
    for (let j = idx + 1; j < text.length; j++) {
      if (CURLY_QUOTE_CHAR_RE.test(text[j])) {
        nextSpecial = j;
        break;
      }
    }
    DIACRITIC_LATIN_CLUSTER_RE.lastIndex = idx + 1;
    const nextDia = DIACRITIC_LATIN_CLUSTER_RE.exec(text);
    if (nextDia && nextDia.index < nextSpecial) {
      nextSpecial = nextDia.index;
    }

    clusters.push({ text: text.slice(idx, nextSpecial), kind: 'normal' });
    idx = nextSpecial;
  }

  return clusters;
}

export function emitTypographyRunsXml(
  text: string,
  baseRPrXml: string | undefined,
  opts: RunTypographyOptions,
): string {
  if (!text) {
    const rPr = baseRPrXml || '';
    return `<w:r>${rPr}<w:t xml:space="preserve"></w:t></w:r>`;
  }

  const needsQuoteCheck = Boolean(opts.quoteLang) && CURLY_QUOTE_CHAR_RE.test(text);
  const needsDiacriticCheck = DIACRITIC_LATIN_TEST_RE.test(text);
  if (!needsQuoteCheck && !needsDiacriticCheck) {
    const rPr = baseRPrXml || '';
    return `<w:r>${rPr}<w:t xml:space="preserve">${escapeXml(text)}</w:t></w:r>`;
  }

  const clusters = splitTypographyClusters(text);
  const runWesternFont = extractRunWesternFont(baseRPrXml);
  const quoteWestern =
    (opts.preferRunWesternForQuotes && runWesternFont) || opts.quoteWesternFont;
  const diaWestern =
    (opts.preferRunWesternForDiacritics && runWesternFont) || opts.diacriticWesternFont;

  let quoteLockedRPr: string | undefined;
  let diaLockedRPr: string | undefined;
  const baseRPr = baseRPrXml || '';

  const resolveRPrForKind = (kind: TextCluster['kind']): string => {
    if (kind === 'quote' && opts.quoteLang) {
      if (quoteLockedRPr === undefined) {
        quoteLockedRPr =
          opts.quoteLang === 'en'
            ? applyWesternFontLockToRPr(baseRPrXml, quoteWestern)
            : applyEastAsiaQuoteHintToRPr(baseRPrXml, opts.quoteEastAsiaFont);
      }
      return quoteLockedRPr;
    }
    if (kind === 'diacritic') {
      if (diaLockedRPr === undefined) {
        diaLockedRPr = applyWesternFontLockToRPr(baseRPrXml, diaWestern);
      }
      return diaLockedRPr;
    }
    return baseRPr;
  };

  let out = '';
  let curRPr: string | null = null;
  let buf = '';

  for (const cl of clusters) {
    const rPr = resolveRPrForKind(cl.kind);
    if (curRPr === null) {
      curRPr = rPr;
      buf = cl.text;
    } else if (rPr === curRPr) {
      buf += cl.text;
    } else {
      out += `<w:r>${curRPr}<w:t xml:space="preserve">${escapeXml(buf)}</w:t></w:r>`;
      curRPr = rPr;
      buf = cl.text;
    }
  }
  if (curRPr !== null) {
    out += `<w:r>${curRPr}<w:t xml:space="preserve">${escapeXml(buf)}</w:t></w:r>`;
  }

  return out;
}

export interface PostProcessTypographyOptions extends RunTypographyOptions {
  normalizeQuotes: boolean;
}

interface VisibleTextSlot {
  runEl: XmlElement;
  textEl: XmlElement;
  rawText: string;
}

function collectVisibleRunsInContainer(container: XmlElement): {
  slots: VisibleTextSlot[];
  runsWithVisibleText: Set<XmlElement>;
} {
  const slots: VisibleTextSlot[] = [];
  const runsWithVisibleText = new Set<XmlElement>();
  let fieldDepth = 0;
  const inInstrMode: boolean[] = [];

  const walk = (node: XmlElement) => {
    for (const ch of childElements(node)) {
      const ln = localName(ch);
      if (SKIP_XML_CONTAINER_NAMES.has(ln)) continue;

      if (ln === 'r') {
        const rChildren = childElements(ch);
        let hasInstrText = false;
        for (const rc of rChildren) {
          const rcn = localName(rc);
          if (rcn === 'instrText' || rcn === 'delInstrText') {
            hasInstrText = true;
          } else if (rcn === 'fldChar') {
            const ft = getWAttr(rc, 'fldCharType');
            if (ft === 'begin') {
              fieldDepth += 1;
              inInstrMode.push(true);
            } else if (ft === 'separate') {
              if (inInstrMode.length > 0) inInstrMode[inInstrMode.length - 1] = false;
            } else if (ft === 'end') {
              if (inInstrMode.length > 0) inInstrMode.pop();
              fieldDepth = Math.max(0, fieldDepth - 1);
            }
          }
        }
        const currentlyInFieldCode = inInstrMode.some(Boolean);
        if (!hasInstrText && !currentlyInFieldCode) {
          for (const rc of rChildren) {
            if (localName(rc) === 't') {
              slots.push({
                runEl: ch,
                textEl: rc,
                rawText: rc.textContent ?? '',
              });
              runsWithVisibleText.add(ch);
            }
          }
        }
        continue;
      }

      if (ln === 'fldSimple') {
        walk(ch);
        continue;
      }

      if (ln === 'ins' || ln === 'hyperlink' || ln === 'smartTag' || ln === 'sdt' || ln === 'sdtContent') {
        walk(ch);
      }
    }
  };

  walk(container);
  return { slots, runsWithVisibleText };
}

function wrapXmlFragment(rawXml: string): string {
  return `<w:document xmlns:w="${W_NS}" xmlns:m="${M_NS}" xmlns:r="${R_NS}" xmlns:wp="${WP_NS}" xmlns:a="${A_NS}" xmlns:pic="${PIC_NS}" xmlns:v="${V_NS}" xmlns:mc="${MC_NS}" xmlns:w14="${W14_NS}">${rawXml}</w:document>`;
}

function unwrapSerializedFragment(serializedRoot: string): string {
  const m = serializedRoot.match(/^<w:document\b[^>]*>([\s\S]*)<\/w:document>$/);
  return m ? m[1] : serializedRoot;
}

function replaceRunWithExpandedRuns(
  runEl: XmlElement,
  doc: ReturnType<DOMParser['parseFromString']>,
  parser: DOMParser,
  serializer: XMLSerializer,
  newTextsByNode: Map<XmlElement, string>,
  opts: PostProcessTypographyOptions,
): void {
  const parent = runEl.parentNode;
  if (!parent) return;

  const rChildren = childElements(runEl);
  const rPrEl = rChildren.find((c) => localName(c) === 'rPr');
  let baseRPrXml: string | undefined;
  if (rPrEl) {
    baseRPrXml = serializer
      .serializeToString(rPrEl)
      .replace(/\s+xmlns:w="http:\/\/schemas\.openxmlformats\.org\/wordprocessingml\/2006\/main"/g, '');
  }

  let needsSplit = false;
  for (const rc of rChildren) {
    if (localName(rc) !== 't') continue;
    const nextTxt = newTextsByNode.get(rc) ?? (rc.textContent ?? '');
    if (
      (opts.normalizeQuotes && opts.quoteLang && CURLY_QUOTE_CHAR_RE.test(nextTxt)) ||
      DIACRITIC_LATIN_TEST_RE.test(nextTxt)
    ) {
      needsSplit = true;
      break;
    }
  }

  if (!needsSplit) {
    // Only update <w:t> text in-place if normalized without needing run splits
    for (const rc of rChildren) {
      if (localName(rc) === 't' && newTextsByNode.has(rc)) {
        const nextTxt = newTextsByNode.get(rc)!;
        if (nextTxt !== (rc.textContent ?? '')) {
          while (rc.firstChild) rc.removeChild(rc.firstChild);
          rc.appendChild(doc.createTextNode(nextTxt));
          rc.setAttribute('xml:space', 'preserve');
        }
      }
    }
    return;
  }

  const replacementFragments: string[] = [];
  for (const rc of rChildren) {
    const ln = localName(rc);
    if (ln === 'rPr') continue;
    if (ln === 't') {
      const txt = newTextsByNode.get(rc) ?? (rc.textContent ?? '');
      replacementFragments.push(emitTypographyRunsXml(txt, baseRPrXml, opts));
    } else {
      const serializedChild = serializer
        .serializeToString(rc)
        .replace(/\s+xmlns:w="http:\/\/schemas\.openxmlformats\.org\/wordprocessingml\/2006\/main"/g, '');
      replacementFragments.push(`<w:r>${baseRPrXml ?? ''}${serializedChild}</w:r>`);
    }
  }

  const parsedFrag = parser.parseFromString(
    wrapXmlFragment(replacementFragments.join('')),
    'application/xml',
  );
  if (!parsedFrag.documentElement) return;
  for (const newRun of childElements(parsedFrag.documentElement)) {
    const imported = doc.importNode ? doc.importNode(newRun, true) : newRun;
    parent.insertBefore(imported, runEl);
  }
  parent.removeChild(runEl);
}

export function postProcessOoxmlNodeTypography(
  rawXml: string,
  opts: PostProcessTypographyOptions,
): string {
  if (!rawXml) return rawXml;
  const mightNeedQuotes = opts.normalizeQuotes && ANY_QUOTE_TEST_RE.test(rawXml);
  const mightNeedDiacritics = DIACRITIC_LATIN_TEST_RE.test(rawXml);
  if (!mightNeedQuotes && !mightNeedDiacritics) {
    return rawXml;
  }

  try {
    const parser = new DOMParser();
    const serializer = new XMLSerializer();
    const dom = parser.parseFromString(wrapXmlFragment(rawXml), 'application/xml');
    const root = dom.documentElement;
    if (!root) return rawXml;

    // Collect paragraphs in document order; if none (e.g., citation fragment of <w:r> siblings), process root directly
    const paragraphs: XmlElement[] = [];
    const allNodes = root.getElementsByTagName('*');
    for (let i = 0; i < allNodes.length; i++) {
      const el = allNodes[i];
      if (localName(el) === 'p') {
        paragraphs.push(el);
      }
    }
    const containers = paragraphs.length > 0 ? paragraphs : [root];

    let anyModified = false;
    for (const container of containers) {
      const { slots, runsWithVisibleText } = collectVisibleRunsInContainer(container);
      if (slots.length === 0) continue;

      const newTextsByNode = new Map<XmlElement, string>();
      if (opts.normalizeQuotes) {
        const normalized = normalizeSmartQuotesAcrossSegments(
          slots.map((s) => ({ text: s.rawText, convertible: true })),
        );
        for (let i = 0; i < slots.length; i++) {
          newTextsByNode.set(slots[i].textEl, normalized[i]);
          if (normalized[i] !== slots[i].rawText) anyModified = true;
        }
      } else {
        for (const s of slots) {
          newTextsByNode.set(s.textEl, s.rawText);
        }
      }

      for (const runEl of runsWithVisibleText) {
        const tNodes = childElements(runEl).filter((c) => localName(c) === 't');
        const hasTargetChars = tNodes.some((tn) => {
          const txt = newTextsByNode.get(tn) ?? (tn.textContent ?? '');
          return (
            (opts.normalizeQuotes && opts.quoteLang && CURLY_QUOTE_CHAR_RE.test(txt)) ||
            DIACRITIC_LATIN_TEST_RE.test(txt) ||
            txt !== (tn.textContent ?? '')
          );
        });
        if (!hasTargetChars) continue;
        anyModified = true;
        replaceRunWithExpandedRuns(runEl, dom, parser, serializer, newTextsByNode, opts);
      }
    }

    if (!anyModified) return rawXml;
    return unwrapSerializedFragment(serializer.serializeToString(root));
  } catch {
    return rawXml;
  }
}
