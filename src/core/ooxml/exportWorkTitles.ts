import { DOMParser, XMLSerializer, type Element as XmlElement, type Node as XmlNode } from '@xmldom/xmldom';
import type {
  AiPrivacyPolicy,
  AppSettings,
  CustomWorkTitleTerm,
  DocxStyleSidecar,
  EditorFormat,
  ResolvedPaperLanguage,
  WordParagraphRoleKey,
  WorkTitleExportDecision,
  WorkTitleFormatStyle,
  WorkTitleOverrideDecision,
} from '../../types/archive';
import { callAiChat, resolveEffectiveAiPolicy } from '../aiGateway';
import {
  collectVisibleRunsInContainer,
  mergeRPrXml,
  unwrapSerializedFragment,
  wrapXmlFragment,
} from './exportTypography';
import { classifyEditedBlock, normalizeBodyLines, type ParsedEditBlock } from './tableQuoteEngine';
import { resolveExportSemanticRoles } from './templateEngine';

export interface WorkTitleCandidate {
  key: string;
  blockIndex: number;
  blockKey: string;
  text: string;
  startOffset: number;
  endOffset: number;
  excerpt: string;
  suggestedStyle: WorkTitleFormatStyle;
  effectiveAction: WorkTitleOverrideDecision;
  baseCategory: 'recommended' | 'suspected';
  source: 'heuristic' | 'ai' | 'manual';
  reasonLabel: string;
  wrappedInQuotes?: boolean;
  semanticRole?: WordParagraphRoleKey;
  overrideDecision?: WorkTitleOverrideDecision;
}

export interface WorkTitleAnalysisResult {
  recommendedItems: WorkTitleCandidate[];
  suspectedItems: WorkTitleCandidate[];
  ignoredRecommendedItems: WorkTitleCandidate[];
  allItems: WorkTitleCandidate[];
  effectiveDecisions: WorkTitleExportDecision[];
}

export interface AiDetectedWorkTitle {
  blockIndex: number;
  text: string;
  style?: WorkTitleFormatStyle;
  reason?: string;
}

interface TextSpan {
  start: number;
  end: number;
}

interface ProtectedInfo {
  allProtected: TextSpan[];
  alreadyGuillemet: TextSpan[];
  alreadyItalic: TextSpan[];
}

function fnv1aHash(str: string): string {
  let hash = 2166136261;
  for (let i = 0; i < str.length; i++) {
    hash ^= str.charCodeAt(i);
    hash = Math.imul(hash, 16777619);
  }
  return (hash >>> 0).toString(36);
}

export function computeWorkTitleBlockKey(plainText: string, occIndex = 0): string {
  const norm = plainText.replace(/\s+/g, ' ').trim();
  const sample = norm.slice(0, 160);
  return `blk_${fnv1aHash(`${occIndex}:${norm.length}:${sample}`)}`;
}

export function computeWorkTitleCandidateKey(
  blockKey: string,
  text: string,
  occInBlock = 0,
): string {
  return `wt_${fnv1aHash(`${blockKey}::${occInBlock}::${text}`)}`;
}

const CJK_RE = /[\u3400-\u4DBF\u4E00-\u9FFF]/;

export function suggestWorkTitleStyle(text: string): WorkTitleFormatStyle {
  return CJK_RE.test(text) ? 'guillemet' : 'italic';
}

function collectProtectedSpans(text: string, format: EditorFormat): ProtectedInfo {
  const allProtected: TextSpan[] = [];
  const alreadyGuillemet: TextSpan[] = [];
  const alreadyItalic: TextSpan[] = [];

  const addMatches = (re: RegExp, target?: TextSpan[]) => {
    for (const m of text.matchAll(re)) {
      const idx = m.index ?? 0;
      const span = { start: idx, end: idx + m[0].length };
      allProtected.push(span);
      target?.push(span);
    }
  };

  addMatches(/\$\$[\s\S]*?\$\$/g);
  addMatches(/\$[^$\n]+\$/g);
  addMatches(/\[@(?:zotero|endnote):\d{3}\]/g);
  addMatches(/\[\^fn\d+\]/g);
  addMatches(/https?:\/\/\S+/g);
  addMatches(/《[^》\n]+》/g, alreadyGuillemet);

  if (format === 'markdown') {
    addMatches(/`[^`\n]+`/g);
    addMatches(/\*\*\*[^*\n]+\*\*\*/g, alreadyItalic);
    addMatches(/(?<!\*)\*(?!\*)([^*\n]+)\*(?!\*)/g, alreadyItalic);
  } else {
    addMatches(/\\textit\{[^{}]+\}/g, alreadyItalic);
    addMatches(/\\emph\{[^{}]+\}/g, alreadyItalic);
  }

  return { allProtected, alreadyGuillemet, alreadyItalic };
}

function overlapsAny(start: number, end: number, spans: TextSpan[]): boolean {
  for (const s of spans) {
    if (start < s.end && end > s.start) return true;
  }
  return false;
}

function buildExcerpt(text: string, start: number, end: number, maxRadius = 26): string {
  const left = Math.max(0, start - maxRadius);
  const right = Math.min(text.length, end + maxRadius);
  const prefix = left > 0 ? '…' : '';
  const suffix = right < text.length ? '…' : '';
  return `${prefix}${text.slice(left, right).replace(/\s+/g, ' ')}${suffix}`;
}

const QUOTE_PAIRS: Array<[string, string]> = [
  ['“', '”'],
  ['"', '"'],
  ['‘', '’'],
  ["'", "'"],
];

function hasSurroundingQuotes(text: string, start: number, end: number): boolean {
  if (start <= 0 || end >= text.length) return false;
  const before = text[start - 1];
  const after = text[end];
  return QUOTE_PAIRS.some(([l, r]) => before === l && after === r);
}

const ZH_LEADING_STRIP_RE =
  /^(?:参见|详见|引用|引自|出自|摘自|阅读|研读|重读|基于|著有|出版了|撰写了|所著|写的|在于|关于|对于|以及|或者|但是|然而|在|于|据|见|对|将|把|从|由|其|该|这|此|本|的|与|和|及|或|中|里)+/;

const ZH_STOP_TITLES = new Set([
  '这',
  '该',
  '此',
  '上述',
  '有关',
  '相关',
  '经典',
  '重要',
  '学术',
  '研究',
  '以下',
  '如下',
  '这些',
  '那些',
  '著作',
  '专著',
  '论文',
  '文章',
  '作品',
  '书籍',
  '若干',
  '多部',
  '一部',
  '一本',
  '其他',
  '作者',
  '学者',
  '文献',
  '理论',
  '方法',
]);

const CANONICAL_ZH_CLASSICS = [
  '红楼梦',
  '三国演义',
  '水浒传',
  '西游记',
  '资治通鉴',
  '道德经',
  '文心雕龙',
  '世说新语',
  '梦溪笔谈',
  '天工开物',
  '本草纲目',
  '黄帝内经',
  '孙子兵法',
  '共产党宣言',
  '道德情操论',
  '社会契约论',
  '论法的精神',
  '尼各马可伦理学',
  '纯粹理性批判',
  '存在与时间',
  '精神现象学',
  '物种起源',
  '乡土中国',
  '江村经济',
  '中国哲学简史',
  '万历十五年',
  '枪炮、病菌与钢铁',
  '人类简史',
  '乌合之众',
  '君主论',
  '利维坦',
  '梦的解析',
  '自私的基因',
  '科学革命的结构',
  '规训与惩罚',
  '疯癫与文明',
  '想象的共同体',
  '百年孤独',
  '追忆似水年华',
  '战争与和平',
  '罪与罚',
  '悲惨世界',
  '傲慢与偏见',
  '麦田里的守望者',
  '时间简史',
  '思考，快与慢',
  '浪潮之巅',
  '平凡的世界',
  '白鹿原',
  '资本论',
  '国富论',
  '理想国',
  '东方学',
  '史记',
];

const CANONICAL_EN_CLASSICS = [
  'The Structure of Scientific Revolutions',
  'On the Origin of Species',
  'The Origin of Species',
  'The Wealth of Nations',
  'Critique of Pure Reason',
  'Being and Time',
  'The Social Contract',
  'The Spirit of the Laws',
  'Nicomachean Ethics',
  'Das Kapital',
  'The Communist Manifesto',
  'Discipline and Punish',
  'Imagined Communities',
  'Thinking, Fast and Slow',
  'Guns, Germs, and Steel',
  'A Brief History of Time',
  'The Art of Computer Programming',
  'One Hundred Years of Solitude',
  'Crime and Punishment',
  'Pride and Prejudice',
  'The Great Gatsby',
  'To Kill a Mockingbird',
  'The Interpretation of Dreams',
  'The Selfish Gene',
  'Silent Spring',
  'War and Peace',
  'Les Misérables',
  'The Republic',
  'The Prince',
  'Orientalism',
  'Leviathan',
];

const EN_STOP_LAST_WORDS = new Set([
  'university',
  'institute',
  'department',
  'laboratory',
  'association',
  'corporation',
  'company',
  'foundation',
  'committee',
  'ministry',
  'conference',
  'symposium',
  'proceedings',
  'model',
  'models',
  'network',
  'networks',
  'algorithm',
  'algorithms',
  'method',
  'methods',
  'framework',
  'frameworks',
  'system',
  'systems',
  'architecture',
  'dataset',
  'datasets',
  'benchmark',
  'benchmarks',
  'learning',
  'intelligence',
  'table',
  'figure',
  'section',
  'chapter',
  'appendix',
  'states',
  'kingdom',
  'republic',
  'china',
  'america',
  'europe',
  'york',
  'london',
  'beijing',
  'shanghai',
  'paris',
  'berlin',
  'tokyo',
  'al',
  'et',
]);

const EN_EXPLICIT_WORK_NOUNS =
  /(?:book|monograph|treatise|novel|textbook|volume|classic|journal|magazine|newspaper|titled|entitled|wrote|authored|published|edition\s+of|translation\s+of)\b/i;

const EN_TITLE_WORD = "(?:[A-Z][A-Za-z0-9'’\\-]*|[A-Z]{2,})";
const EN_MINOR_WORD = '(?:of|the|and|in|on|to|for|a|an|with|by|from|at|as|into|or|nor|but|via|&)';
const EN_TITLE_PHRASE = `${EN_TITLE_WORD}(?:\\s+(?:${EN_MINOR_WORD}\\s+)*${EN_TITLE_WORD}){1,10}(?::\\s+${EN_TITLE_WORD}(?:\\s+(?:${EN_MINOR_WORD}\\s+)*${EN_TITLE_WORD}){0,6})?`;

const EN_PRE_CUE_RE = new RegExp(
  `\\b(?:[Ii]n|[Ff]rom|[Ss]ee|[Cc]f\\.|[Rr]ead(?:ing)?|[Aa]uthored|[Ww]rote|[Pp]ublished|[Tt]itled|[Ee]ntitled|[Bb]ook|[Mm]onograph|[Tt]reatise|[Nn]ovel|[Tt]extbook|[Vv]olume|[Cc]lassic|[Jj]ournal|[Mm]agazine|[Nn]ewspaper|[Ee]dition\\s+of|[Tt]ranslation\\s+of)\\s+(?:the\\s+(?:book|monograph|novel|treatise|textbook|work|journal|volume)\\s+)?(?:(?:his|her|their|its|[A-Z][a-z]+['’]s)\\s+)?(["“'‘])?(${EN_TITLE_PHRASE})(["”'’])?`,
  'g',
);

const EN_POST_CUE_RE = new RegExp(
  `(["“'‘])?(${EN_TITLE_PHRASE})(["”'’])?(?=\\s*\\((?:1[5-9]\\d{2}|20\\d{2})\\)|\\s+by\\s+[A-Z][a-z]+\\s+[A-Z][a-z]+|\\s*一书)`,
  'g',
);

const APA_REF_BOOK_RE =
  /\(\d{4}[a-z]?\)\.\s+([^.?!\n]{4,120})\.\s+(?:[^.\n]*(?:Press|Publishers?|Publishing|Books|Springer|Elsevier|Routledge|Wiley|Penguin|Harper|Macmillan|McGraw-Hill|Pearson|Sage|Palgrave|Addison-Wesley|O'Reilly|Clarendon|Vintage|Basic Books|Norton|Random House|Simon\s*&\s*Schuster))/g;

const EDITED_VOL_RE = /\bIn\s+[^(\n]{2,60}\((?:Eds?\.?)\),\s*([A-Z][^(\n]{3,100}?)\s*\(pp?\.\s*\d+/g;

const LATIN_SUSPECTED_RE =
  /\b(?:in\s+situ|in\s+vivo|in\s+vitro|a\s+priori|a\s+posteriori|per\s+se|de\s+facto|ceteris\s+paribus|inter\s+alia|mutatis\s+mutandis|et\s+al\.)\b/g;

function isPlausibleEnWorkTitle(phrase: string, hasExplicitNounOrPostCue: boolean, quoted: boolean): boolean {
  const words = phrase.trim().split(/\s+/).filter(Boolean);
  if (words.length < 2 || words.length > 12) return false;
  const lastRaw = words[words.length - 1].replace(/^[^A-Za-z]+|[^A-Za-z]+$/g, '').toLowerCase();
  if (!lastRaw || EN_STOP_LAST_WORDS.has(lastRaw)) return false;
  if (!hasExplicitNounOrPostCue && !quoted && words.length < 3) return false;
  // Reject all-uppercase acronyms like "IEEE" + "ACM"
  if (words.every((w) => /^[A-Z0-9\-]+$/.test(w))) return false;
  return true;
}

function isGbtReferenceEntry(content: string, semanticRole?: WordParagraphRoleKey): boolean {
  if (semanticRole === 'refBody' && /\[[MJCDRNSP](?:\/[A-Z]+)?\]/.test(content)) {
    return true;
  }
  return /\[\d+\]\s+.+\[[MJCDRNSP](?:\/[A-Z]+)?\]/.test(content);
}

function cleanZhCandidate(raw: string): { text: string; leadTrimmed: number } {
  let s = raw;
  let leadTrimmed = 0;
  const ctxSep = s.match(
    /^.*?(?:参见|详见|引用|引自|出自|摘自|阅读|研读|重读|基于|所著|编写的|编著的|撰写的|著的|写的|著有|出版了|撰写了|在于|关于|对于|(?:作者|学者|本文|文中|其|他|她|他们|我们|人们)?(?:在|据|见|从|由|把|将|对))/,
  );
  if (ctxSep && s.length - ctxSep[0].length >= 2) {
    leadTrimmed += ctxSep[0].length;
    s = s.slice(ctxSep[0].length);
  }
  const stripped = s.replace(ZH_LEADING_STRIP_RE, '');
  if (stripped.length >= 2) {
    leadTrimmed += s.length - stripped.length;
    s = stripped;
  }
  return { text: s.trim(), leadTrimmed };
}

interface RawCandidateHit {
  text: string;
  start: number;
  end: number;
  suggestedStyle: WorkTitleFormatStyle;
  baseCategory: 'recommended' | 'suspected';
  source: 'heuristic' | 'ai' | 'manual';
  reasonLabel: string;
  wrappedInQuotes?: boolean;
}

function findCustomTermMatchesInBlock(
  content: string,
  term: CustomWorkTitleTerm,
  protectedInfo: ProtectedInfo,
): RawCandidateHit[] {
  const q = term.text.trim();
  if (!q) return [];
  const hits: RawCandidateHit[] = [];
  const startsAscii = /^[A-Za-z0-9]/.test(q);
  const endsAscii = /[A-Za-z0-9]$/.test(q);

  let fromIdx = 0;
  while (fromIdx < content.length) {
    const idx = content.indexOf(q, fromIdx);
    if (idx < 0) break;
    const end = idx + q.length;
    fromIdx = idx + 1;

    if (startsAscii && idx > 0 && /[A-Za-z0-9]/.test(content[idx - 1])) continue;
    if (endsAscii && end < content.length && /[A-Za-z0-9]/.test(content[end])) continue;
    if (overlapsAny(idx, end, protectedInfo.allProtected)) continue;

    hits.push({
      text: q,
      start: idx,
      end,
      suggestedStyle: term.style,
      baseCategory: 'recommended',
      source: 'manual',
      reasonLabel: '手动添加',
      wrappedInQuotes: hasSurroundingQuotes(content, idx, end),
    });
  }
  return hits;
}

function collectHeuristicHitsInBlock(
  content: string,
  format: EditorFormat,
  semanticRole: WordParagraphRoleKey | undefined,
  protectedInfo: ProtectedInfo,
  docxItalicStrings: Set<string>,
): RawCandidateHit[] {
  const hits: RawCandidateHit[] = [];
  const isGbtRef = isGbtReferenceEntry(content, semanticRole);

  if (!isGbtRef) {
    // 1. Chinese Post-cue: "...一书 / 专著 / 原著 / 译著"
    const zhPostRe = /([\u4e00-\u9fff][\u4e00-\u9fff·：:]{1,18})(?=(?:一书|专著|原著|译著|全书|名著|巨著))/g;
    for (const m of content.matchAll(zhPostRe)) {
      const idx = m.index ?? 0;
      const cleaned = cleanZhCandidate(m[1]);
      if (cleaned.text.length < 2 || ZH_STOP_TITLES.has(cleaned.text)) continue;
      const start = idx + cleaned.leadTrimmed;
      const end = start + cleaned.text.length;
      if (overlapsAny(start, end, protectedInfo.allProtected)) continue;
      hits.push({
        text: cleaned.text,
        start,
        end,
        suggestedStyle: 'guillemet',
        baseCategory: 'recommended',
        source: 'heuristic',
        reasonLabel: '书籍语境匹配',
        wrappedInQuotes: hasSurroundingQuotes(content, start, end),
      });
    }

    // 2. Chinese Pre-cue: "著作 / 专著 / 代表作 / 著有 / 出版了 ..."
    const zhPreRe =
      /(?:著作|专著|代表作|名著|经典著作|长篇小说|中篇小说|短篇小说|译著|原著|书名(?:为|是)|著有|编著了?|合著了?|出版了?)\s*([“"‘'])?([\u4e00-\u9fff][\u4e00-\u9fff·：:\-]{1,20})([”"’'])?/g;
    for (const m of content.matchAll(zhPreRe)) {
      const fullIdx = m.index ?? 0;
      const qOpen = m[1] ?? '';
      let rawTitle = m[2];
      const qClose = m[3] ?? '';
      // Trim trailing stop markers like "一书", "中", "的", "是", "为"
      rawTitle = rawTitle.replace(/(?:一书|专著|全书|[中是的为与和及等])$/, '');
      if (rawTitle.length < 2 || ZH_STOP_TITLES.has(rawTitle)) continue;
      const start = fullIdx + m[0].indexOf(m[2]);
      const end = start + rawTitle.length;
      if (overlapsAny(start, end, protectedInfo.allProtected)) continue;
      const quoted =
        (Boolean(qOpen) && Boolean(qClose)) || hasSurroundingQuotes(content, start, end);
      hits.push({
        text: rawTitle,
        start,
        end,
        suggestedStyle: 'guillemet',
        baseCategory: 'recommended',
        source: 'heuristic',
        reasonLabel: '著作引出语',
        wrappedInQuotes: quoted,
      });
    }

    // 3. Canonical Chinese classics
    for (const classic of CANONICAL_ZH_CLASSICS) {
      let from = 0;
      while (from < content.length) {
        const idx = content.indexOf(classic, from);
        if (idx < 0) break;
        const end = idx + classic.length;
        from = idx + 1;
        if (overlapsAny(idx, end, protectedInfo.allProtected)) continue;
        hits.push({
          text: classic,
          start: idx,
          end,
          suggestedStyle: 'guillemet',
          baseCategory: 'recommended',
          source: 'heuristic',
          reasonLabel: '经典著作名',
          wrappedInQuotes: hasSurroundingQuotes(content, idx, end),
        });
      }
    }

    // 4. Quoted CJK title suspected ("“...论/史/传/志/导论...”")
    const zhQuotedSuspectRe =
      /[“"]([\u4e00-\u9fff][\u4e00-\u9fff·]{1,16}(?:论|史|传|志|集|导论|概论|原理|指南|手册|演义|通史|简史|纲要|全书|辞典|词典|白皮书|蓝皮书))[”"]/g;
    for (const m of content.matchAll(zhQuotedSuspectRe)) {
      const idx = m.index ?? 0;
      const title = m[1];
      if (ZH_STOP_TITLES.has(title)) continue;
      const start = idx + 1;
      const end = start + title.length;
      if (overlapsAny(start, end, protectedInfo.allProtected)) continue;
      hits.push({
        text: title,
        start,
        end,
        suggestedStyle: 'guillemet',
        baseCategory: 'suspected',
        source: 'heuristic',
        reasonLabel: '疑似书名（引号内）',
        wrappedInQuotes: true,
      });
    }
  }

  // 5. English contextual pre-cue
  for (const m of content.matchAll(EN_PRE_CUE_RE)) {
    const fullMatch = m[0];
    const qOpen = m[1] ?? '';
    const phrase = m[2];
    const qClose = m[3] ?? '';
    const start = (m.index ?? 0) + fullMatch.indexOf(phrase);
    const end = start + phrase.length;
    if (docxItalicStrings.has(phrase)) continue;
    if (overlapsAny(start, end, protectedInfo.allProtected)) continue;
    const hasExplicitNoun = EN_EXPLICIT_WORK_NOUNS.test(fullMatch.slice(0, fullMatch.indexOf(phrase)));
    const quoted = (Boolean(qOpen) && Boolean(qClose)) || hasSurroundingQuotes(content, start, end);
    if (!isPlausibleEnWorkTitle(phrase, hasExplicitNoun, quoted)) continue;
    hits.push({
      text: phrase,
      start,
      end,
      suggestedStyle: 'italic',
      baseCategory: 'recommended',
      source: 'heuristic',
      reasonLabel: '英文书籍/著作语境',
      wrappedInQuotes: quoted,
    });
  }

  // 6. English contextual post-cue ("Title (1859)", "Title by Author", "Title一书")
  for (const m of content.matchAll(EN_POST_CUE_RE)) {
    const fullMatch = m[0];
    const qOpen = m[1] ?? '';
    const phrase = m[2];
    const qClose = m[3] ?? '';
    const start = (m.index ?? 0) + fullMatch.indexOf(phrase);
    const end = start + phrase.length;
    if (docxItalicStrings.has(phrase)) continue;
    if (overlapsAny(start, end, protectedInfo.allProtected)) continue;
    const quoted = (Boolean(qOpen) && Boolean(qClose)) || hasSurroundingQuotes(content, start, end);
    if (!isPlausibleEnWorkTitle(phrase, true, quoted)) continue;
    hits.push({
      text: phrase,
      start,
      end,
      suggestedStyle: 'italic',
      baseCategory: 'recommended',
      source: 'heuristic',
      reasonLabel: '书名与年份/作者语境',
      wrappedInQuotes: quoted,
    });
  }

  // 7. Reference book titles (APA/Chicago/Harvard & edited volumes)
  if (semanticRole === 'refBody' || /^\[\d+\]\s+/.test(content)) {
    for (const m of content.matchAll(APA_REF_BOOK_RE)) {
      const title = m[1].trim();
      if (!title || title.includes('*') || title.includes('\\textit')) continue;
      if (docxItalicStrings.has(title)) continue;
      const start = (m.index ?? 0) + m[0].indexOf(title);
      const end = start + title.length;
      if (overlapsAny(start, end, protectedInfo.allProtected)) continue;
      hits.push({
        text: title,
        start,
        end,
        suggestedStyle: 'italic',
        baseCategory: 'recommended',
        source: 'heuristic',
        reasonLabel: '参考文献书名',
        wrappedInQuotes: hasSurroundingQuotes(content, start, end),
      });
    }
    for (const m of content.matchAll(EDITED_VOL_RE)) {
      const title = m[1].trim();
      if (!title || title.includes('*') || title.includes('\\textit')) continue;
      if (docxItalicStrings.has(title)) continue;
      const start = (m.index ?? 0) + m[0].indexOf(title);
      const end = start + title.length;
      if (overlapsAny(start, end, protectedInfo.allProtected)) continue;
      hits.push({
        text: title,
        start,
        end,
        suggestedStyle: 'italic',
        baseCategory: 'recommended',
        source: 'heuristic',
        reasonLabel: '参考文献编著书名',
        wrappedInQuotes: hasSurroundingQuotes(content, start, end),
      });
    }
  }

  // 8. Canonical English classics
  for (const classic of CANONICAL_EN_CLASSICS) {
    let from = 0;
    while (from < content.length) {
      const idx = content.indexOf(classic, from);
      if (idx < 0) break;
      const end = idx + classic.length;
      from = idx + 1;
      if (idx > 0 && /[A-Za-z0-9]/.test(content[idx - 1])) continue;
      if (end < content.length && /[A-Za-z0-9]/.test(content[end])) continue;
      if (docxItalicStrings.has(classic)) continue;
      if (overlapsAny(idx, end, protectedInfo.allProtected)) continue;
      hits.push({
        text: classic,
        start: idx,
        end,
        suggestedStyle: 'italic',
        baseCategory: 'recommended',
        source: 'heuristic',
        reasonLabel: '经典英文著作',
        wrappedInQuotes: hasSurroundingQuotes(content, idx, end),
      });
    }
  }

  // 9. Suspected Latin academic expressions
  for (const m of content.matchAll(LATIN_SUSPECTED_RE)) {
    const start = m.index ?? 0;
    const phrase = m[0];
    const end = start + phrase.length;
    if (docxItalicStrings.has(phrase)) continue;
    if (overlapsAny(start, end, protectedInfo.allProtected)) continue;
    hits.push({
      text: phrase,
      start,
      end,
      suggestedStyle: 'italic',
      baseCategory: 'suspected',
      source: 'heuristic',
      reasonLabel: '拉丁学术短语（疑似需斜体）',
      wrappedInQuotes: false,
    });
  }

  void format;
  return hits;
}

function collectDocxItalicTextsForBlock(
  blockContent: string,
  styleSidecar: DocxStyleSidecar | undefined,
): Set<string> {
  const out = new Set<string>();
  if (!styleSidecar) return out;
  const plain = blockContent.trim();
  const matched = styleSidecar.blocks.find(
    (b) => b.plainText.trim() === plain || b.originalBlockText.trim() === plain,
  );
  if (!matched) return out;
  for (const r of matched.runs) {
    if (!r.rPrXml) continue;
    if (/<(?:w:)?i\b(?![^>]*\bw:val="(?:0|false)")/i.test(r.rPrXml)) {
      const t = r.text.trim();
      if (t) out.add(t);
    }
  }
  return out;
}

export function analyzeWorkTitles(params: {
  bodyText: string;
  format: EditorFormat;
  paperLanguage: ResolvedPaperLanguage;
  overrides?: Record<string, WorkTitleOverrideDecision>;
  customTerms?: CustomWorkTitleTerm[];
  aiCandidates?: AiDetectedWorkTitle[];
  styleSidecar?: DocxStyleSidecar;
}): WorkTitleAnalysisResult {
  const {
    bodyText,
    format,
    paperLanguage,
    overrides,
    customTerms = [],
    aiCandidates = [],
    styleSidecar,
  } = params;
  void paperLanguage;

  const rawBlocks = normalizeBodyLines(bodyText);
  const parsedBlocks: ParsedEditBlock[] = [];
  for (const raw of rawBlocks) {
    const pb = classifyEditedBlock(raw, format);
    if (pb) parsedBlocks.push(pb);
  }
  const semanticRoles = resolveExportSemanticRoles(parsedBlocks);

  const aiByBlock = new Map<number, AiDetectedWorkTitle[]>();
  for (const ai of aiCandidates) {
    const t = ai.text.trim();
    if (!t) continue;
    const list = aiByBlock.get(ai.blockIndex) ?? [];
    list.push(ai);
    aiByBlock.set(ai.blockIndex, list);
  }

  const blockOccCounts: Record<string, number> = {};
  const allItems: WorkTitleCandidate[] = [];

  for (let blockIdx = 0; blockIdx < parsedBlocks.length; blockIdx++) {
    const blk = parsedBlocks[blockIdx];
    if (blk.kind !== 'paragraph' && blk.kind !== 'heading' && blk.kind !== 'table') continue;
    const content = blk.content;
    if (!content.trim()) continue;

    const norm = content.replace(/\s+/g, ' ').trim();
    const blkOcc = blockOccCounts[norm] ?? 0;
    blockOccCounts[norm] = blkOcc + 1;
    const blockKey = computeWorkTitleBlockKey(content, blkOcc);
    const semanticRole = semanticRoles[blockIdx];
    const protectedInfo = collectProtectedSpans(content, format);
    const docxItalics = collectDocxItalicTextsForBlock(content, styleSidecar);

    const rawHits: RawCandidateHit[] = [];

    // Manual custom terms first (highest priority)
    for (const term of customTerms) {
      rawHits.push(...findCustomTermMatchesInBlock(content, term, protectedInfo));
    }

    // Heuristics
    rawHits.push(
      ...collectHeuristicHitsInBlock(content, format, semanticRole, protectedInfo, docxItalics),
    );

    // AI verified hits
    for (const ai of aiByBlock.get(blockIdx) ?? []) {
      const q = ai.text.trim();
      let from = 0;
      while (from < content.length) {
        const idx = content.indexOf(q, from);
        if (idx < 0) break;
        const end = idx + q.length;
        from = idx + 1;
        if (overlapsAny(idx, end, protectedInfo.allProtected)) continue;
        rawHits.push({
          text: q,
          start: idx,
          end,
          suggestedStyle: ai.style ?? suggestWorkTitleStyle(q),
          baseCategory: 'recommended',
          source: 'ai',
          reasonLabel: ai.reason?.trim() || 'AI 深度识别',
          wrappedInQuotes: hasSurroundingQuotes(content, idx, end),
        });
      }
    }

    // Deduplicate & resolve overlaps (priority: manual > recommended heuristic > ai > suspected; longer span wins ties)
    const priorityScore = (h: RawCandidateHit): number => {
      const src = h.source === 'manual' ? 3000 : h.baseCategory === 'recommended' ? 2000 : 1000;
      return src + (h.end - h.start);
    };
    rawHits.sort((a, b) => priorityScore(b) - priorityScore(a) || a.start - b.start);

    const accepted: RawCandidateHit[] = [];
    for (const h of rawHits) {
      if (accepted.some((a) => h.start < a.end && h.end > a.start)) continue;
      accepted.push(h);
    }
    accepted.sort((a, b) => a.start - b.start);

    const textOccInBlock: Record<string, number> = {};
    for (const h of accepted) {
      const tOcc = textOccInBlock[h.text] ?? 0;
      textOccInBlock[h.text] = tOcc + 1;
      const key = computeWorkTitleCandidateKey(blockKey, h.text, tOcc);
      const overrideDecision = overrides?.[key];
      const effectiveAction: WorkTitleOverrideDecision =
        overrideDecision ?? (h.baseCategory === 'recommended' ? h.suggestedStyle : 'ignore');

      allItems.push({
        key,
        blockIndex: blockIdx,
        blockKey,
        text: h.text,
        startOffset: h.start,
        endOffset: h.end,
        excerpt: buildExcerpt(content, h.start, h.end),
        suggestedStyle: h.suggestedStyle,
        effectiveAction,
        baseCategory: h.baseCategory,
        source: h.source,
        reasonLabel: h.reasonLabel,
        wrappedInQuotes: h.wrappedInQuotes,
        semanticRole,
        overrideDecision,
      });
    }
  }

  const recommendedItems = allItems.filter((it) => it.effectiveAction !== 'ignore');
  const suspectedItems = allItems.filter(
    (it) => it.baseCategory === 'suspected' && it.effectiveAction === 'ignore',
  );
  const ignoredRecommendedItems = allItems.filter(
    (it) => it.baseCategory === 'recommended' && it.effectiveAction === 'ignore',
  );

  const effectiveDecisions: WorkTitleExportDecision[] = recommendedItems.map((it) => ({
    blockIndex: it.blockIndex,
    text: it.text,
    style: it.effectiveAction as WorkTitleFormatStyle,
    replaceSurroundingQuotes: Boolean(it.wrappedInQuotes),
  }));

  return {
    recommendedItems,
    suspectedItems,
    ignoredRecommendedItems,
    allItems,
    effectiveDecisions,
  };
}

interface TextReplacementOp {
  start: number;
  end: number;
  style: WorkTitleFormatStyle;
  replaceQuotes: boolean;
  text: string;
}

function findBlockReplacementOps(
  plainText: string,
  decisions: WorkTitleExportDecision[],
  protectedInfo: ProtectedInfo,
): TextReplacementOp[] {
  if (!plainText || decisions.length === 0) return [];
  const sorted = [...decisions].sort((a, b) => b.text.length - a.text.length);
  const ops: TextReplacementOp[] = [];

  for (const dec of sorted) {
    const q = dec.text;
    if (!q) continue;
    const startsAscii = /^[A-Za-z0-9]/.test(q);
    const endsAscii = /[A-Za-z0-9]$/.test(q);
    let from = 0;
    while (from < plainText.length) {
      const idx = plainText.indexOf(q, from);
      if (idx < 0) break;
      const end = idx + q.length;
      from = idx + 1;

      if (startsAscii && idx > 0 && /[A-Za-z0-9]/.test(plainText[idx - 1])) continue;
      if (endsAscii && end < plainText.length && /[A-Za-z0-9]/.test(plainText[end])) continue;
      if (overlapsAny(idx, end, protectedInfo.allProtected)) continue;
      if (dec.style === 'guillemet' && idx > 0 && plainText[idx - 1] === '《' && plainText[end] === '》') {
        continue;
      }
      if (ops.some((o) => idx < o.end && end > o.start)) continue;

      const replaceQuotes =
        Boolean(dec.replaceSurroundingQuotes) && hasSurroundingQuotes(plainText, idx, end);
      ops.push({
        start: replaceQuotes ? idx - 1 : idx,
        end: replaceQuotes ? end + 1 : end,
        style: dec.style,
        replaceQuotes,
        text: q,
      });
    }
  }

  ops.sort((a, b) => a.start - b.start);
  return ops;
}

export function applyWorkTitlesToBlockText(
  content: string,
  format: EditorFormat,
  decisions: WorkTitleExportDecision[],
): string {
  if (!content || decisions.length === 0) return content;
  const protectedInfo = collectProtectedSpans(content, format);
  const ops = findBlockReplacementOps(content, decisions, protectedInfo);
  if (ops.length === 0) return content;

  let out = '';
  let cursor = 0;
  for (const op of ops) {
    if (op.start < cursor) continue;
    out += content.slice(cursor, op.start);
    if (op.style === 'guillemet') {
      out += `《${op.text}》`;
    } else {
      out += format === 'markdown' ? `*${op.text}*` : `\\textit{${op.text}}`;
    }
    cursor = op.end;
  }
  out += content.slice(cursor);
  return out;
}

export function applyWorkTitlesToDocumentText(
  bodyText: string,
  format: EditorFormat,
  decisions: WorkTitleExportDecision[],
): string {
  if (!bodyText || decisions.length === 0) return bodyText;
  const byBlock = new Map<number, WorkTitleExportDecision[]>();
  for (const d of decisions) {
    const arr = byBlock.get(d.blockIndex) ?? [];
    arr.push(d);
    byBlock.set(d.blockIndex, arr);
  }

  const rawBlocks = normalizeBodyLines(bodyText);
  const out: string[] = [];
  let parsedIdx = 0;
  let changed = false;

  for (const raw of rawBlocks) {
    const blk = classifyEditedBlock(raw, format);
    if (!blk) {
      out.push(raw);
      continue;
    }
    const curIdx = parsedIdx++;
    const blockDecs = byBlock.get(curIdx);
    if (!blockDecs || blockDecs.length === 0) {
      out.push(raw);
      continue;
    }

    if (blk.kind === 'paragraph') {
      const updated = applyWorkTitlesToBlockText(blk.content, format, blockDecs);
      if (updated !== blk.content) {
        changed = true;
        if (blk.isQuote) {
          out.push(
            format === 'markdown'
              ? updated
                  .split('\n')
                  .map((l) => `> ${l}`)
                  .join('\n')
              : `\\begin{quote}\n${updated}\n\\end{quote}`,
          );
        } else {
          out.push(updated);
        }
        continue;
      }
    } else if (blk.kind === 'heading' && blk.headingLevel) {
      const updated = applyWorkTitlesToBlockText(blk.content, format, blockDecs);
      if (updated !== blk.content) {
        changed = true;
        if (format === 'markdown') {
          out.push(`${'#'.repeat(blk.headingLevel)} ${updated}`);
        } else {
          const cmd =
            blk.headingLevel <= 1 ? 'section' : blk.headingLevel === 2 ? 'subsection' : 'subsubsection';
          out.push(`\\${cmd}{${updated}}`);
        }
        continue;
      }
    } else if (blk.kind === 'table' && blk.tableRows && blk.tableRows.length > 0 && format === 'markdown') {
      const lines = raw.split('\n');
      let tblChanged = false;
      const nextLines = lines.map((line) => {
        if (/^\s*\|?(?:\s*:?-{3,}:?\s*\|)+\s*:?-{3,}:?\s*\|?\s*$/.test(line)) {
          return line;
        }
        if (!line.includes('|')) return line;
        const updatedLine = applyWorkTitlesToBlockText(line, format, blockDecs);
        if (updatedLine !== line) tblChanged = true;
        return updatedLine;
      });
      if (tblChanged) {
        changed = true;
        out.push(nextLines.join('\n'));
        continue;
      }
    }

    out.push(raw);
  }

  return changed ? out.join('\n\n') : bodyText;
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

function getWAttr(el: XmlElement | null | undefined, name: string): string {
  if (!el) return '';
  return el.getAttribute(`w:${name}`) || el.getAttribute(name) || '';
}

function isRunItalicEnabled(rPrEl: XmlElement | undefined): boolean {
  if (!rPrEl) return false;
  const iEl = childElements(rPrEl).find((c) => localName(c) === 'i');
  if (!iEl) return false;
  const val = getWAttr(iEl, 'val').toLowerCase();
  return val !== '0' && val !== 'false';
}

function escapeXmlText(str: string): string {
  return str
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/g, '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

export function applyWorkTitlesToOoxml(
  rawBlockXml: string,
  decisions: WorkTitleExportDecision[],
): string {
  if (!rawBlockXml || decisions.length === 0) return rawBlockXml;

  try {
    const parser = new DOMParser();
    const serializer = new XMLSerializer();
    const dom = parser.parseFromString(wrapXmlFragment(rawBlockXml), 'application/xml');
    const root = dom.documentElement;
    if (!root) return rawBlockXml;

    const allNodes = root.getElementsByTagName('*');
    const paragraphs: XmlElement[] = [];
    for (let i = 0; i < allNodes.length; i++) {
      if (localName(allNodes[i]) === 'p') paragraphs.push(allNodes[i]);
    }
    const containers = paragraphs.length > 0 ? paragraphs : [root];

    let anyModified = false;

    for (const container of containers) {
      const { slots, runsWithVisibleText } = collectVisibleRunsInContainer(container);
      if (slots.length === 0) continue;

      const plainText = slots.map((s) => s.rawText).join('');
      const charItalic = new Array<boolean>(plainText.length).fill(false);
      const slotGlobalRanges = new Map<XmlElement, { start: number; end: number }>();

      let offset = 0;
      for (const s of slots) {
        const rPrEl = childElements(s.runEl).find((c) => localName(c) === 'rPr');
        const isItalic = isRunItalicEnabled(rPrEl);
        const start = offset;
        const end = start + s.rawText.length;
        slotGlobalRanges.set(s.textEl, { start, end });
        for (let k = start; k < end; k++) charItalic[k] = isItalic;
        offset = end;
      }

      const protectedInfo = collectProtectedSpans(plainText, 'markdown');
      const ops = findBlockReplacementOps(plainText, decisions, protectedInfo);
      if (ops.length === 0) continue;

      // Per-character transformation state across plainText
      const addItalic = new Array<boolean>(plainText.length).fill(false);
      const replaceCharWith = new Map<number, string>();
      const insertBeforeChar = new Map<number, string>();
      const insertAfterChar = new Map<number, string>();

      let containerModified = false;
      for (const op of ops) {
        const innerStart = op.replaceQuotes ? op.start + 1 : op.start;
        const innerEnd = op.replaceQuotes ? op.end - 1 : op.end;

        if (op.style === 'italic') {
          let allAlreadyItalic = true;
          for (let k = innerStart; k < innerEnd; k++) {
            if (!charItalic[k]) {
              allAlreadyItalic = false;
              break;
            }
          }
          if (allAlreadyItalic && !op.replaceQuotes) continue;
          if (op.replaceQuotes) {
            replaceCharWith.set(op.start, '');
            replaceCharWith.set(op.end - 1, '');
          }
          for (let k = innerStart; k < innerEnd; k++) addItalic[k] = true;
          containerModified = true;
        } else {
          // guillemet
          if (op.replaceQuotes) {
            replaceCharWith.set(op.start, '《');
            replaceCharWith.set(op.end - 1, '》');
          } else {
            insertBeforeChar.set(innerStart, `${insertBeforeChar.get(innerStart) ?? ''}《`);
            insertAfterChar.set(innerEnd - 1, `》${insertAfterChar.get(innerEnd - 1) ?? ''}`);
          }
          containerModified = true;
        }
      }

      if (!containerModified) continue;

      for (const runEl of runsWithVisibleText) {
        const parent = runEl.parentNode;
        if (!parent) continue;
        const rChildren = childElements(runEl);
        const rPrEl = rChildren.find((c) => localName(c) === 'rPr');
        const baseRPrXml = rPrEl
          ? serializer
              .serializeToString(rPrEl)
              .replace(/\s+xmlns:w="http:\/\/schemas\.openxmlformats\.org\/wordprocessingml\/2006\/main"/g, '')
          : undefined;
        const italicRPrXml = mergeRPrXml(baseRPrXml, { italic: true });

        // Check if this run actually touches any modified offsets
        const tNodes = rChildren.filter((c) => localName(c) === 't');
        const touchesRun = tNodes.some((tn) => {
          const range = slotGlobalRanges.get(tn);
          if (!range) return false;
          for (let g = range.start; g < range.end; g++) {
            if (
              addItalic[g] ||
              replaceCharWith.has(g) ||
              insertBeforeChar.has(g) ||
              insertAfterChar.has(g)
            ) {
              return true;
            }
          }
          return false;
        });
        if (!touchesRun) continue;

        const fragments: string[] = [];
        for (const rc of rChildren) {
          const ln = localName(rc);
          if (ln === 'rPr') continue;
          if (ln !== 't') {
            const serialized = serializer
              .serializeToString(rc)
              .replace(/\s+xmlns:w="http:\/\/schemas\.openxmlformats\.org\/wordprocessingml\/2006\/main"/g, '');
            fragments.push(`<w:r>${baseRPrXml ?? ''}${serialized}</w:r>`);
            continue;
          }
          const range = slotGlobalRanges.get(rc);
          const txt = rc.textContent ?? '';
          if (!range) {
            fragments.push(`<w:r>${baseRPrXml ?? ''}<w:t xml:space="preserve">${escapeXmlText(txt)}</w:t></w:r>`);
            continue;
          }

          let curItalic: boolean | null = null;
          let buf = '';
          const flushBuf = () => {
            if (curItalic === null || buf.length === 0) return;
            const rPr = curItalic ? italicRPrXml : (baseRPrXml ?? '');
            fragments.push(`<w:r>${rPr}<w:t xml:space="preserve">${escapeXmlText(buf)}</w:t></w:r>`);
            buf = '';
          };

          for (let i = 0; i < txt.length; i++) {
            const g = range.start + i;
            const before = insertBeforeChar.get(g) ?? '';
            const after = insertAfterChar.get(g) ?? '';
            const ch = replaceCharWith.has(g) ? replaceCharWith.get(g)! : txt[i];
            const pieceItalic = addItalic[g];

            if (before) {
              if (curItalic !== null && curItalic !== false) flushBuf();
              curItalic = false;
              buf += before;
            }
            if (ch) {
              if (curItalic !== null && curItalic !== pieceItalic) flushBuf();
              curItalic = pieceItalic;
              buf += ch;
            }
            if (after) {
              if (curItalic !== null && curItalic !== false) flushBuf();
              curItalic = false;
              buf += after;
            }
          }
          flushBuf();
        }

        const parsedFrag = parser.parseFromString(wrapXmlFragment(fragments.join('')), 'application/xml');
        if (parsedFrag.documentElement) {
          for (const newRun of childElements(parsedFrag.documentElement)) {
            const imported = dom.importNode ? dom.importNode(newRun, true) : newRun;
            parent.insertBefore(imported, runEl);
          }
          parent.removeChild(runEl);
          anyModified = true;
        }
      }
    }

    if (!anyModified) return rawBlockXml;
    return unwrapSerializedFragment(serializer.serializeToString(root));
  } catch {
    return rawBlockXml;
  }
}

export function parseAiWorkTitleResponse(
  rawResponse: string,
  parsedBlocks: ParsedEditBlock[],
): AiDetectedWorkTitle[] {
  if (!rawResponse) return [];
  const cleaned = rawResponse
    .replace(/<think>[\s\S]*?<\/think>/gi, '')
    .trim();

  const jsonMatch = cleaned.match(/\[[\s\S]*\]/);
  if (!jsonMatch) return [];

  try {
    const arr = JSON.parse(jsonMatch[0]);
    if (!Array.isArray(arr)) return [];
    const verified: AiDetectedWorkTitle[] = [];
    const seen = new Set<string>();

    for (const item of arr) {
      if (!item || typeof item !== 'object') continue;
      const obj = item as Record<string, unknown>;
      const blockIndex = Number(obj.blockIndex);
      const text = typeof obj.text === 'string' ? obj.text.trim() : '';
      if (!Number.isInteger(blockIndex) || blockIndex < 0 || blockIndex >= parsedBlocks.length) continue;
      if (text.length < 2 || text.length > 120) continue;

      const blk = parsedBlocks[blockIndex];
      if (!blk || (blk.kind !== 'paragraph' && blk.kind !== 'heading' && blk.kind !== 'table')) continue;
      if (!blk.content.includes(text)) continue;

      const rawStyle = typeof obj.style === 'string' ? obj.style.trim().toLowerCase() : '';
      const style: WorkTitleFormatStyle =
        rawStyle === 'guillemet' || rawStyle === 'italic'
          ? rawStyle
          : suggestWorkTitleStyle(text);
      const reason = typeof obj.reason === 'string' ? obj.reason.trim() : undefined;
      const dedupKey = `${blockIndex}::${text}`;
      if (seen.has(dedupKey)) continue;
      seen.add(dedupKey);

      verified.push({ blockIndex, text, style, reason });
    }
    return verified;
  } catch {
    return [];
  }
}

export async function detectWorkTitlesWithAi(params: {
  bodyText: string;
  format: EditorFormat;
  paperLanguage: ResolvedPaperLanguage;
  settings: AppSettings;
  spacePolicy: AiPrivacyPolicy;
  docPolicyOverride?: AiPrivacyPolicy;
  isVaultSpace?: boolean;
}): Promise<AiDetectedWorkTitle[]> {
  const {
    bodyText,
    format,
    paperLanguage,
    settings,
    spacePolicy,
    docPolicyOverride,
    isVaultSpace = false,
  } = params;
  const policy = resolveEffectiveAiPolicy(spacePolicy, docPolicyOverride, isVaultSpace);
  const rawBlocks = normalizeBodyLines(bodyText);
  const parsedBlocks: ParsedEditBlock[] = [];
  for (const raw of rawBlocks) {
    const pb = classifyEditedBlock(raw, format);
    if (pb) parsedBlocks.push(pb);
  }
  if (parsedBlocks.length === 0) return [];

  const chunks: Array<Array<{ idx: number; content: string }>> = [];
  let currentChunk: Array<{ idx: number; content: string }> = [];
  let currentChars = 0;

  for (let i = 0; i < parsedBlocks.length; i++) {
    const blk = parsedBlocks[i];
    if (blk.kind !== 'paragraph' && blk.kind !== 'heading' && blk.kind !== 'table') continue;
    const text = blk.content.trim();
    if (!text) continue;
    if (currentChars + text.length > 10000 && currentChunk.length > 0) {
      chunks.push(currentChunk);
      currentChunk = [];
      currentChars = 0;
    }
    currentChunk.push({ idx: i, content: text });
    currentChars += text.length;
  }
  if (currentChunk.length > 0) chunks.push(currentChunk);

  const systemPrompt =
    'You are an academic copy-editor. Identify ONLY unformatted book titles, monograph titles, journal/newspaper titles, classical works, or Latin/foreign terms in the numbered paragraphs below that require guillemets (《...》) or italics (*...* / \\textit{...}). ' +
    'Do NOT include titles already wrapped in 《...》, *...*, or \\textit{...}. Do NOT include author names, universities, software libraries, or generic technical concepts. ' +
    `Paper primary language: ${paperLanguage === 'en' ? 'English' : 'Chinese'}. ` +
    'Return strictly a JSON array of objects: [{"blockIndex": <number>, "text": "<exact substring from that paragraph>", "style": "guillemet" | "italic", "reason": "<short label>"}]. If none, return [].';

  const allDetected: AiDetectedWorkTitle[] = [];
  for (const chunk of chunks.slice(0, 4)) {
    const userPrompt = chunk.map((c) => `[${c.idx}] ${c.content}`).join('\n\n');
    const resp = await callAiChat({
      settings,
      policy,
      systemPrompt,
      userPrompt,
      fallback: () => '[]',
      allowNetworkFallback: true,
      skipSkills: true,
      skipPhrasebankGuide: true,
      taskType: 'general',
    });
    allDetected.push(...parseAiWorkTitleResponse(resp.text, parsedBlocks));
  }

  return allDetected;
}
