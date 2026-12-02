import type { EditorFormat } from '../types/archive';

export type SelectionGranularity =
  | 'word'
  | 'sentence'
  | 'paragraph'
  | 'heading-4'
  | 'heading-3'
  | 'heading-2'
  | 'heading-1';

export type SelectionCycleAction =
  | 'expand-sentence'
  | 'expand-paragraph'
  | 'expand-h4'
  | 'expand-h3'
  | 'expand-h2'
  | 'expand-h1'
  | 'shrink-word';

export interface TextRange {
  from: number;
  to: number;
}

export interface HeadingSectionSpan {
  level: 1 | 2 | 3 | 4;
  title: string;
  from: number;
  to: number;
}

export interface SelectionCycleState {
  currentLevel: SelectionGranularity;
  nextAction: SelectionCycleAction;
  nextRange: TextRange;
  availableSteps: SelectionGranularity[];
}

interface LineMeta {
  index: number;
  text: string;
  from: number;
  to: number;
  headingLevel: 1 | 2 | 3 | 4 | null;
  headingTitle: string;
}

function splitLinesWithOffsets(text: string): LineMeta[] {
  const lines: LineMeta[] = [];
  let offset = 0;
  let idx = 0;
  let inFence = false;
  const rawLines = text.split('\n');

  for (let i = 0; i < rawLines.length; i++) {
    const raw = rawLines[i];
    const from = offset;
    const to = offset + raw.length;
    const trimmed = raw.trim();

    if (/^```/.test(trimmed) || /^\\begin\{(?:verbatim|lstlisting|minted)\}/.test(trimmed)) {
      inFence = !inFence;
    }

    let headingLevel: 1 | 2 | 3 | 4 | null = null;
    let headingTitle = '';

    if (!inFence) {
      const mdMatch = raw.match(/^\s*(#{1,4})\s+(.+?)\s*$/);
      if (mdMatch) {
        headingLevel = mdMatch[1].length as 1 | 2 | 3 | 4;
        headingTitle = mdMatch[2];
      } else {
        const texMatch = raw.match(
          /^\s*\\(section|subsection|subsubsection|paragraph)\*?(?:\[[^\]]*\])?\{(.+?)\}\s*$/,
        );
        if (texMatch) {
          const cmd = texMatch[1];
          headingLevel =
            cmd === 'section'
              ? 1
              : cmd === 'subsection'
                ? 2
                : cmd === 'subsubsection'
                  ? 3
                  : 4;
          headingTitle = texMatch[2];
        }
      }
    }

    lines.push({
      index: idx,
      text: raw,
      from,
      to,
      headingLevel,
      headingTitle,
    });

    offset = to + 1;
    idx += 1;
  }

  return lines;
}

function clampRange(text: string, range: TextRange): TextRange {
  const max = text.length;
  const from = Math.max(0, Math.min(max, range.from));
  const to = Math.max(from, Math.min(max, range.to));
  return { from, to };
}

function trimRangeWhitespace(text: string, range: TextRange): TextRange {
  const clamped = clampRange(text, range);
  let { from, to } = clamped;
  while (from < to && /\s/.test(text[from])) from++;
  while (to > from && /\s/.test(text[to - 1])) to--;
  return { from, to };
}

function findLineIndexAt(lines: LineMeta[], pos: number): number {
  const safe = Math.max(0, pos);
  for (let i = 0; i < lines.length; i++) {
    if (safe <= lines[i].to || i === lines.length - 1) {
      return i;
    }
  }
  return 0;
}

/**
 * Parses heading section spans for Markdown (#..####) and LaTeX (\section..\paragraph).
 */
export function parseHeadingSections(
  text: string,
  _format: EditorFormat = 'markdown',
): HeadingSectionSpan[] {
  const lines = splitLinesWithOffsets(text);
  const headings: HeadingSectionSpan[] = [];

  for (let i = 0; i < lines.length; i++) {
    const ln = lines[i];
    if (ln.headingLevel === null) continue;
    const lvl = ln.headingLevel;
    let endLineIdx = lines.length - 1;
    for (let j = i + 1; j < lines.length; j++) {
      const nextLvl = lines[j].headingLevel;
      if (nextLvl !== null && nextLvl <= lvl) {
        endLineIdx = j - 1;
        break;
      }
    }
    while (endLineIdx > i && lines[endLineIdx].text.trim().length === 0) {
      endLineIdx -= 1;
    }
    headings.push({
      level: lvl,
      title: ln.headingTitle,
      from: ln.from,
      to: lines[endLineIdx].to,
    });
  }

  return headings;
}

/**
 * Resolves the enclosing paragraph span covering [from, to].
 */
export function getParagraphRange(text: string, from: number, to: number): TextRange {
  if (!text.length) return { from: 0, to: 0 };
  const lines = splitLinesWithOffsets(text);
  const clamped = clampRange(text, { from, to });
  const startLineIdx = findLineIndexAt(lines, clamped.from);
  const endPos = clamped.to > clamped.from ? clamped.to - 1 : clamped.to;
  const endLineIdx = findLineIndexAt(lines, endPos);

  if (
    startLineIdx === endLineIdx &&
    lines[startLineIdx].headingLevel !== null
  ) {
    return trimRangeWhitespace(text, {
      from: lines[startLineIdx].from,
      to: lines[startLineIdx].to,
    });
  }

  let s = startLineIdx;
  while (
    s > 0 &&
    lines[s - 1].text.trim().length > 0 &&
    lines[s - 1].headingLevel === null
  ) {
    s -= 1;
  }

  let e = endLineIdx;
  while (
    e < lines.length - 1 &&
    lines[e + 1].text.trim().length > 0 &&
    lines[e + 1].headingLevel === null
  ) {
    e += 1;
  }

  return trimRangeWhitespace(text, {
    from: lines[s].from,
    to: lines[e].to,
  });
}

function isProtectedPeriod(segment: string, periodIdx: number): boolean {
  const before = segment.slice(Math.max(0, periodIdx - 12), periodIdx + 1);
  const after = segment.slice(periodIdx + 1, periodIdx + 4);
  if (/\d$/.test(segment.slice(Math.max(0, periodIdx - 1), periodIdx)) && /^\d/.test(after)) {
    return true;
  }
  if (/(?:e\.g\.|i\.e\.|et al\.|Fig\.|Eq\.|Sec\.|Tab\.|Ref\.|No\.|Dr\.|Prof\.|vs\.)$/i.test(before)) {
    return true;
  }
  return false;
}

function splitParagraphIntoSentenceRanges(
  text: string,
  para: TextRange,
): TextRange[] {
  const slice = text.slice(para.from, para.to);
  if (!slice.trim()) return [para];

  const ranges: TextRange[] = [];
  let segStart = 0;
  let mathInline = false;

  for (let i = 0; i < slice.length; i++) {
    const ch = slice[i];
    if (ch === '$' && (i === 0 || slice[i - 1] !== '\\')) {
      mathInline = !mathInline;
      continue;
    }
    if (mathInline) continue;

    const isZhEnd = ch === '。' || ch === '！' || ch === '？' || ch === '；';
    const isEnEnd = (ch === '.' || ch === '!' || ch === '?') && !isProtectedPeriod(slice, i);

    if (isZhEnd || isEnEnd) {
      let endIdx = i + 1;
      while (endIdx < slice.length && /[”’"')\]\}》】]/.test(slice[endIdx])) {
        endIdx += 1;
      }
      if (isEnEnd && endIdx < slice.length && !/\s/.test(slice[endIdx]) && !/[\n\r]/.test(slice[endIdx])) {
        continue;
      }
      const trimmed = trimRangeWhitespace(text, {
        from: para.from + segStart,
        to: para.from + endIdx,
      });
      if (trimmed.to > trimmed.from) {
        ranges.push(trimmed);
      }
      segStart = endIdx;
      i = endIdx - 1;
    }
  }

  if (segStart < slice.length) {
    const tail = trimRangeWhitespace(text, {
      from: para.from + segStart,
      to: para.to,
    });
    if (tail.to > tail.from) {
      ranges.push(tail);
    }
  }

  return ranges.length > 0 ? ranges : [para];
}

/**
 * Resolves the sentence (or minimal union of sentences) covering [from, to].
 */
export function getSentenceRange(text: string, from: number, to: number): TextRange {
  const para = getParagraphRange(text, from, to);
  const clamped = trimRangeWhitespace(text, { from, to });
  const sentences = splitParagraphIntoSentenceRanges(text, para);

  const overlapping = sentences.filter(
    (s) => s.to > clamped.from && s.from < clamped.to,
  );
  if (overlapping.length > 0) {
    return {
      from: overlapping[0].from,
      to: overlapping[overlapping.length - 1].to,
    };
  }

  const containing = sentences.find((s) => clamped.from >= s.from && clamped.from <= s.to);
  return containing ?? sentences[0] ?? para;
}

/**
 * Resolves the word around `pos` (supports English identifiers, LaTeX commands, and CJK words via Intl.Segmenter).
 */
export function getWordRange(text: string, pos: number): TextRange {
  if (!text.length) return { from: 0, to: 0 };
  const safePos = Math.max(0, Math.min(text.length - 1, pos));
  const para = getParagraphRange(text, safePos, safePos + 1);
  const slice = text.slice(para.from, para.to);
  const relPos = Math.max(0, Math.min(slice.length - 1, safePos - para.from));

  const SegmenterCtor =
    typeof Intl !== 'undefined' && 'Segmenter' in Intl
      ? (Intl as unknown as {
          Segmenter: new (
            locale: string,
            opts: { granularity: 'word' },
          ) => { segment: (input: string) => Iterable<{ segment: string; index: number; isWordLike?: boolean }> };
        }).Segmenter
      : null;

  if (SegmenterCtor) {
    const segmenter = new SegmenterCtor('zh-CN', { granularity: 'word' });
    for (const seg of segmenter.segment(slice)) {
      const start = seg.index;
      const end = start + seg.segment.length;
      if (relPos >= start && relPos < end && seg.segment.trim().length > 0) {
        return { from: para.from + start, to: para.from + end };
      }
    }
  }

  let l = relPos;
  let r = relPos + 1;
  const wordChar = /[A-Za-z0-9_\u4e00-\u9fff-]/;
  while (l > 0 && wordChar.test(slice[l - 1])) l--;
  while (r < slice.length && wordChar.test(slice[r])) r++;
  return { from: para.from + l, to: para.from + r };
}

/**
 * Lists enclosing heading spans from innermost (H4..H1) to outermost (H1).
 */
export function resolveEnclosingHeadings(
  text: string,
  from: number,
  to: number,
  format: EditorFormat = 'markdown',
): HeadingSectionSpan[] {
  const sections = parseHeadingSections(text, format);
  const clamped = trimRangeWhitespace(text, { from, to });
  const enclosing = sections.filter(
    (s) => s.from <= clamped.from && s.to >= clamped.to,
  );
  enclosing.sort((a, b) => b.level - a.level);
  return enclosing;
}

function headingLevelToGranularity(level: 1 | 2 | 3 | 4): SelectionGranularity {
  switch (level) {
    case 4:
      return 'heading-4';
    case 3:
      return 'heading-3';
    case 2:
      return 'heading-2';
    case 1:
    default:
      return 'heading-1';
  }
}

function granularityToAction(level: SelectionGranularity): SelectionCycleAction {
  switch (level) {
    case 'word':
      return 'shrink-word';
    case 'sentence':
      return 'expand-sentence';
    case 'paragraph':
      return 'expand-paragraph';
    case 'heading-4':
      return 'expand-h4';
    case 'heading-3':
      return 'expand-h3';
    case 'heading-2':
      return 'expand-h2';
    case 'heading-1':
      return 'expand-h1';
  }
}

export function getCycleActionLabelKey(
  action: SelectionCycleAction,
):
  | 'expandToSentence'
  | 'expandToParagraph'
  | 'expandToHeading4'
  | 'expandToHeading3'
  | 'expandToHeading2'
  | 'expandToHeading1'
  | 'shrinkToWord' {
  switch (action) {
    case 'expand-sentence':
      return 'expandToSentence';
    case 'expand-paragraph':
      return 'expandToParagraph';
    case 'expand-h4':
      return 'expandToHeading4';
    case 'expand-h3':
      return 'expandToHeading3';
    case 'expand-h2':
      return 'expandToHeading2';
    case 'expand-h1':
      return 'expandToHeading1';
    case 'shrink-word':
      return 'shrinkToWord';
  }
}

/**
 * Determines available expansion/shrink cycle steps around anchorRange and computes the next step.
 */
export function inspectSelectionCycle(
  text: string,
  anchorRange: TextRange,
  currentRange: TextRange,
  format: EditorFormat = 'markdown',
): SelectionCycleState {
  const cleanAnchor = trimRangeWhitespace(text, anchorRange);
  const cleanCurrent = trimRangeWhitespace(text, currentRange);
  const wordAnchor =
    cleanAnchor.to > cleanAnchor.from ? cleanAnchor : getWordRange(text, cleanAnchor.from);

  const sentenceRange = getSentenceRange(text, wordAnchor.from, wordAnchor.to);
  const paragraphRange = getParagraphRange(text, wordAnchor.from, wordAnchor.to);
  const enclosingHeadings = resolveEnclosingHeadings(
    text,
    paragraphRange.from,
    paragraphRange.to,
    format,
  );

  const steps: SelectionGranularity[] = ['word'];
  const stepRanges = new Map<SelectionGranularity, TextRange>();
  stepRanges.set('word', wordAnchor);

  if (
    sentenceRange.from < wordAnchor.from ||
    sentenceRange.to > wordAnchor.to ||
    sentenceRange.to - sentenceRange.from > wordAnchor.to - wordAnchor.from
  ) {
    steps.push('sentence');
    stepRanges.set('sentence', sentenceRange);
  } else {
    steps.push('sentence');
    stepRanges.set('sentence', sentenceRange);
  }

  steps.push('paragraph');
  stepRanges.set('paragraph', paragraphRange);

  for (const h of enclosingHeadings) {
    const gran = headingLevelToGranularity(h.level);
    steps.push(gran);
    stepRanges.set(gran, trimRangeWhitespace(text, { from: h.from, to: h.to }));
  }

  // Detect current level by comparing currentRange against step ranges from coarsest to finest
  let currentLevel: SelectionGranularity = 'word';
  for (let i = steps.length - 1; i >= 0; i--) {
    const gran = steps[i];
    const r = stepRanges.get(gran)!;
    if (gran === 'word') {
      currentLevel = 'word';
      break;
    }
    if (cleanCurrent.from <= r.from && cleanCurrent.to >= r.to) {
      currentLevel = gran;
      break;
    }
    if (
      gran === 'sentence' &&
      cleanCurrent.from >= r.from &&
      cleanCurrent.to <= r.to &&
      cleanCurrent.to - cleanCurrent.from >= Math.max(1, (r.to - r.from) * 0.85)
    ) {
      currentLevel = 'sentence';
      break;
    }
    if (
      gran === 'paragraph' &&
      cleanCurrent.from >= r.from &&
      cleanCurrent.to <= r.to &&
      cleanCurrent.to - cleanCurrent.from > sentenceRange.to - sentenceRange.from
    ) {
      currentLevel = 'paragraph';
      break;
    }
  }

  const curIdx = steps.indexOf(currentLevel);
  const nextIdx = curIdx >= 0 && curIdx + 1 < steps.length ? curIdx + 1 : 0;
  const nextLevel = steps[nextIdx];
  let nextRange = stepRanges.get(nextLevel) ?? wordAnchor;

  // If sentence equals paragraph (single-sentence paragraph), expanding to paragraph still keeps clean range
  if (nextLevel === 'word') {
    nextRange = wordAnchor;
  }

  return {
    currentLevel,
    nextAction: granularityToAction(nextLevel),
    nextRange,
    availableSteps: steps,
  };
}

/**
 * Resolves the block range to wrap with the rounded animated border:
 * - word / sentence -> containing paragraph
 * - paragraph / multi-paragraph / heading -> full selected block lines
 */
export function resolveContainerBlockRange(
  text: string,
  from: number,
  to: number,
  format: EditorFormat = 'markdown',
): { containerFrom: number; containerTo: number; isSubParagraphSelection: boolean } {
  const clean = trimRangeWhitespace(text, { from, to });
  const para = getParagraphRange(text, clean.from, clean.to);
  const headings = resolveEnclosingHeadings(text, clean.from, clean.to, format);
  const insideSingleParagraph =
    clean.from >= para.from &&
    clean.to <= para.to &&
    (clean.from > para.from || clean.to < para.to);

  const isHeadingExact = headings.some(
    (h) => clean.from <= h.from + 1 && clean.to >= h.to - 1,
  );

  if (insideSingleParagraph && !isHeadingExact) {
    return {
      containerFrom: para.from,
      containerTo: para.to,
      isSubParagraphSelection: true,
    };
  }

  const lines = splitLinesWithOffsets(text);
  const sIdx = findLineIndexAt(lines, clean.from);
  const eIdx = findLineIndexAt(lines, Math.max(clean.from, clean.to - 1));
  return {
    containerFrom: lines[sIdx].from,
    containerTo: lines[eIdx].to,
    isSubParagraphSelection: false,
  };
}
