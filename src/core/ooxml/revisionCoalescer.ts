export interface ParagraphToken {
  kind: 'text' | 'del' | 'ins';
  text: string;
  commentIds: string[];
  rPrXml?: string;
  isProtected?: boolean;
  author?: string;
  date?: string;
}

export interface ParaMarkRevision {
  kind: 'insert' | 'delete';
  author: string;
  date: string;
}

export interface CoalescedSegment {
  text: string;
  commentIds: string[];
  revisionId?: string;
  rPrXml?: string;
}

export interface CoalescedRevisionMeta {
  id: string;
  kind: 'delete' | 'insert' | 'replace';
  author: string;
  date: string;
  originalText: string;
  suggestedText: string;
}

export interface StitchableParagraphAccessors<T> {
  isNormalParagraph(item: T): boolean;
  getTokens(item: T): ParagraphToken[];
  setTokens(item: T, tokens: ParagraphToken[]): void;
  getParaMarkRevision(item: T): ParaMarkRevision | undefined;
  setParaMarkRevision(item: T, rev: ParaMarkRevision | undefined): void;
  hasPageBreakBefore(item: T): boolean;
  hasPageBreakAfter(item: T): boolean;
  hasSectionBreak(item: T): boolean;
  copyTrailingBreakProps(from: T, to: T): void;
  markReviewMarkup(item: T): void;
  onMerged?(absorbed: T, target: T): void;
}

interface TextPart {
  text: string;
  commentIds: string[];
  rPrXml?: string;
}

interface TextNode {
  type: 'text';
  parts: TextPart[];
  text: string;
  isProtected: boolean;
}

interface RevGroup {
  type: 'rev';
  author: string;
  date: string;
  originalParts: TextPart[];
  originalText: string;
  suggestedText: string;
  hasDel: boolean;
  hasIns: boolean;
  changedChars: number;
  bridgedGapChars: number;
  editOpCount: number;
  firstInsRPrXml?: string;
  insertCommentIds: string[];
}

type CoalesceNode = TextNode | RevGroup;

const NON_SENTENCE_PUNCT_OR_SPACE_RE = /^[\s,，、;；:：\-–—/（）()【】\[\]"'“”‘’《》]+$/;
const SENTENCE_PUNCT_OR_SPACE_RE = /^[\s.!?。！？]+$/;
const CONTAINS_NEWLINE_RE = /[\r\n]/;
const CONTAINS_SENTENCE_PUNCT_RE = /[.!?。！？]/;
const CONTAINS_CLAUSE_PUNCT_RE = /[,，、;；:：.!?。！？]/;
const HAS_CJK_RE = /[\u3400-\u9FFF\uF900-\uFAFF]/;
const PROTECTED_TOKEN_RE = /^(?:\[@(?:zotero|endnote):\d{3}\]|\[\^fn[^\]]+\]|!\[[^\]]*\]\(arc-media:\/\/[^)]+\))$/;
const PROTECTED_TOKEN_SPLIT_RE = /(\[@(?:zotero|endnote):\d{3}\]|\[\^fn[^\]]+\]|!\[[^\]]*\]\(arc-media:\/\/[^)]+\))/g;

function isPureNonSentencePunctOrSpace(text: string): boolean {
  return text.length > 0 && text.length <= 4 && NON_SENTENCE_PUNCT_OR_SPACE_RE.test(text);
}

function isPureSentencePunctOrSpace(text: string): boolean {
  return text.length > 0 && text.length <= 3 && SENTENCE_PUNCT_OR_SPACE_RE.test(text);
}

function containsSentencePunct(text: string): boolean {
  return CONTAINS_SENTENCE_PUNCT_RE.test(text);
}

function isShortClusterGlue(text: string): boolean {
  if (CONTAINS_NEWLINE_RE.test(text)) return false;
  if (isPureNonSentencePunctOrSpace(text) || isPureSentencePunctOrSpace(text)) return true;
  if (CONTAINS_CLAUSE_PUNCT_RE.test(text)) return false;
  const trimmed = text.trim();
  if (trimmed.length === 0) return text.length <= 4;
  if (HAS_CJK_RE.test(trimmed)) return trimmed.length <= 4;
  return trimmed.length <= 8 && trimmed.split(/\s+/).length <= 2;
}

function dedupeIds(ids: string[]): string[] {
  if (ids.length <= 1) return [...ids];
  return Array.from(new Set(ids));
}

function mergeCommentIds(target: string[], extra: string[]): string[] {
  if (extra.length === 0) return target;
  if (target.length === 0) return dedupeIds(extra);
  const out = [...target];
  for (const id of extra) {
    if (!out.includes(id)) out.push(id);
  }
  return out;
}

function appendPart(parts: TextPart[], part: TextPart): void {
  if (!part.text) return;
  const prev = parts[parts.length - 1];
  if (
    prev &&
    prev.rPrXml === part.rPrXml &&
    prev.commentIds.length === part.commentIds.length &&
    prev.commentIds.every((id, idx) => id === part.commentIds[idx])
  ) {
    prev.text += part.text;
  } else {
    parts.push({
      text: part.text,
      commentIds: [...part.commentIds],
      rPrXml: part.rPrXml,
    });
  }
}

function mergeGroupWithGapAndNext(left: RevGroup, gap: TextNode, right: RevGroup): RevGroup {
  const originalParts: TextPart[] = [];
  for (const p of left.originalParts) appendPart(originalParts, p);
  for (const p of gap.parts) appendPart(originalParts, p);
  for (const p of right.originalParts) appendPart(originalParts, p);

  const insertCommentIds = mergeCommentIds(left.insertCommentIds, right.insertCommentIds);
  // If an insert-only side carried commentIds and no originalParts existed for it,
  // ensure comment anchors are not dropped when converting to a replace span.
  if (originalParts.length > 0) {
    if (left.originalParts.length === 0 && left.insertCommentIds.length > 0) {
      originalParts[0] = {
        ...originalParts[0],
        commentIds: mergeCommentIds(originalParts[0].commentIds, left.insertCommentIds),
      };
    }
    if (right.originalParts.length === 0 && right.insertCommentIds.length > 0) {
      const lastIdx = originalParts.length - 1;
      originalParts[lastIdx] = {
        ...originalParts[lastIdx],
        commentIds: mergeCommentIds(originalParts[lastIdx].commentIds, right.insertCommentIds),
      };
    }
  }

  return {
    type: 'rev',
    author: left.author,
    date: left.date || right.date,
    originalParts,
    originalText: left.originalText + gap.text + right.originalText,
    suggestedText: left.suggestedText + gap.text + right.suggestedText,
    hasDel: left.hasDel || right.hasDel,
    hasIns: left.hasIns || right.hasIns,
    changedChars: left.changedChars + right.changedChars,
    bridgedGapChars: left.bridgedGapChars + gap.text.length + right.bridgedGapChars,
    editOpCount: left.editOpCount + right.editOpCount,
    firstInsRPrXml: left.firstInsRPrXml ?? right.firstInsRPrXml,
    insertCommentIds,
  };
}

function canPairMerge(left: RevGroup, gap: TextNode, right: RevGroup): boolean {
  const combinedChanged = left.changedChars + right.changedChars;
  const combinedGaps = left.bridgedGapChars + gap.text.length + right.bridgedGapChars;

  if (isPureSentencePunctOrSpace(gap.text)) {
    return combinedChanged >= 12;
  }
  if (containsSentencePunct(gap.text)) {
    return false;
  }

  const hasReplaceSide = (left.hasDel && left.hasIns) || (right.hasDel && right.hasIns);
  const trimmedLen = gap.text.trim().length;

  if (trimmedLen <= 1 && (combinedChanged >= 8 || hasReplaceSide)) {
    return true;
  }
  if (combinedChanged >= 16 && combinedGaps * 3 <= combinedChanged) {
    return true;
  }
  if (hasReplaceSide && trimmedLen <= 3 && combinedChanged >= 12 && combinedGaps * 2 <= combinedChanged) {
    return true;
  }
  return false;
}

/**
 * Stitches consecutive body paragraphs into a single paragraph token stream when
 * Track Changes inserted/deleted paragraph marks (<w:pPr><w:rPr><w:ins/>|<w:del/>)
 * or consecutive pure-insert/pure-delete paragraphs by the same author span multiple paragraphs.
 */
export function stitchParagraphTokenBlocks<T>(
  items: T[],
  acc: StitchableParagraphAccessors<T>,
): T[] {
  const out: T[] = [];

  for (const curr of items) {
    if (out.length === 0) {
      out.push(curr);
      continue;
    }

    const prev = out[out.length - 1];
    if (
      !acc.isNormalParagraph(prev) ||
      !acc.isNormalParagraph(curr) ||
      acc.hasPageBreakAfter(prev) ||
      acc.hasSectionBreak(prev) ||
      acc.hasPageBreakBefore(curr)
    ) {
      out.push(curr);
      continue;
    }

    const prevTokens = acc.getTokens(prev);
    const currTokens = acc.getTokens(curr);
    const prevPm = acc.getParaMarkRevision(prev);
    const currPm = acc.getParaMarkRevision(curr);

    // Absorb an empty spacer paragraph inside an inserted multi-paragraph block
    if (
      currTokens.length === 0 &&
      currPm?.kind === 'insert' &&
      prevPm?.kind === 'insert' &&
      currPm.author === prevPm.author
    ) {
      acc.setParaMarkRevision(prev, currPm);
      acc.copyTrailingBreakProps(curr, prev);
      acc.markReviewMarkup(prev);
      acc.onMerged?.(curr, prev);
      continue;
    }

    if (prevTokens.length === 0 || currTokens.length === 0) {
      out.push(curr);
      continue;
    }

    let separatorToken: ParagraphToken | null = null;

    if (prevPm?.kind === 'insert') {
      separatorToken = {
        kind: 'ins',
        text: '\n\n',
        commentIds: [],
        author: prevPm.author,
        date: prevPm.date,
      };
    } else if (prevPm?.kind === 'delete') {
      separatorToken = {
        kind: 'del',
        text: '\n\n',
        commentIds: [],
        author: prevPm.author,
        date: prevPm.date,
      };
    } else {
      const currFirstAuthor = currTokens[0].author ?? '';
      const currAllSameIns =
        currFirstAuthor.length > 0 &&
        currTokens.every((t) => t.kind === 'ins' && (t.author ?? '') === currFirstAuthor);
      const prevAllSameIns =
        currFirstAuthor.length > 0 &&
        prevTokens.every((t) => t.kind === 'ins' && (t.author ?? '') === currFirstAuthor);

      if (currAllSameIns && prevAllSameIns) {
        separatorToken = {
          kind: 'ins',
          text: '\n\n',
          commentIds: [],
          author: currFirstAuthor,
          date: currTokens[0].date ?? '',
        };
      } else {
        const currAllSameDel =
          currFirstAuthor.length > 0 &&
          currTokens.every((t) => t.kind === 'del' && (t.author ?? '') === currFirstAuthor);
        const prevAllSameDel =
          currFirstAuthor.length > 0 &&
          prevTokens.every((t) => t.kind === 'del' && (t.author ?? '') === currFirstAuthor);

        if (currAllSameDel && prevAllSameDel) {
          separatorToken = {
            kind: 'del',
            text: '\n\n',
            commentIds: [],
            author: currFirstAuthor,
            date: currTokens[0].date ?? '',
          };
        }
      }
    }

    if (!separatorToken) {
      out.push(curr);
      continue;
    }

    acc.setTokens(prev, [...prevTokens, separatorToken, ...currTokens]);
    acc.setParaMarkRevision(prev, currPm);
    acc.copyTrailingBreakProps(curr, prev);
    acc.markReviewMarkup(prev);
    acc.onMerged?.(curr, prev);
  }

  return out;
}

/**
 * Coalesces fragmented Track Changes tokens inside a paragraph into logical
 * revision spans, preserving exact original text and suggested text.
 */
export function coalesceParagraphTokens(
  tokens: ParagraphToken[],
  options: {
    insertionAnchorToken: string;
    nextRevId: () => string;
  },
): {
  segments: CoalescedSegment[];
  revisions: CoalescedRevisionMeta[];
} {
  if (tokens.length === 0) {
    return { segments: [], revisions: [] };
  }

  // Pass A: Zero-gap same-author grouping
  const passA: CoalesceNode[] = [];
  for (const tok of tokens) {
    if (!tok.text) continue;
    if (tok.kind === 'text') {
      const isProt = Boolean(tok.isProtected);
      const prev = passA[passA.length - 1];
      if (!isProt && prev && prev.type === 'text' && !prev.isProtected) {
        appendPart(prev.parts, {
          text: tok.text,
          commentIds: tok.commentIds,
          rPrXml: tok.rPrXml,
        });
        prev.text += tok.text;
      } else {
        passA.push({
          type: 'text',
          parts: [
            {
              text: tok.text,
              commentIds: [...tok.commentIds],
              rPrXml: tok.rPrXml,
            },
          ],
          text: tok.text,
          isProtected: isProt,
        });
      }
      continue;
    }

    const author = tok.author ?? '';
    const date = tok.date ?? '';
    const prev = passA[passA.length - 1];
    if (prev && prev.type === 'rev' && prev.author === author) {
      if (tok.kind === 'del') {
        appendPart(prev.originalParts, {
          text: tok.text,
          commentIds: tok.commentIds,
          rPrXml: tok.rPrXml,
        });
        prev.originalText += tok.text;
        prev.hasDel = true;
      } else {
        prev.suggestedText += tok.text;
        prev.hasIns = true;
        if (!prev.firstInsRPrXml && tok.rPrXml) {
          prev.firstInsRPrXml = tok.rPrXml;
        }
        prev.insertCommentIds = mergeCommentIds(prev.insertCommentIds, tok.commentIds);
      }
      if (!prev.date && date) prev.date = date;
      prev.changedChars += tok.text.length;
      prev.editOpCount += 1;
    } else {
      const isDel = tok.kind === 'del';
      passA.push({
        type: 'rev',
        author,
        date,
        originalParts: isDel
          ? [
              {
                text: tok.text,
                commentIds: [...tok.commentIds],
                rPrXml: tok.rPrXml,
              },
            ]
          : [],
        originalText: isDel ? tok.text : '',
        suggestedText: isDel ? '' : tok.text,
        hasDel: isDel,
        hasIns: !isDel,
        changedChars: tok.text.length,
        bridgedGapChars: 0,
        editOpCount: 1,
        firstInsRPrXml: !isDel ? tok.rPrXml : undefined,
        insertCommentIds: !isDel ? dedupeIds(tok.commentIds) : [],
      });
    }
  }

  // Pass B-1: Guaranteed non-sentence micro-gap merge
  const passB1: CoalesceNode[] = [];
  for (let i = 0; i < passA.length; i++) {
    const node = passA[i];
    const prev = passB1[passB1.length - 1];
    const next = i + 1 < passA.length ? passA[i + 1] : undefined;
    if (
      prev &&
      prev.type === 'rev' &&
      node.type === 'text' &&
      !node.isProtected &&
      isPureNonSentencePunctOrSpace(node.text) &&
      next &&
      next.type === 'rev' &&
      next.author === prev.author
    ) {
      passB1[passB1.length - 1] = mergeGroupWithGapAndNext(prev, node, next);
      i += 1;
      continue;
    }
    passB1.push(node);
  }

  // Pass B-2: Dense local edit-cluster bridging
  const passB2: CoalesceNode[] = [];
  let idx = 0;
  while (idx < passB1.length) {
    const head = passB1[idx];
    if (head.type !== 'rev') {
      passB2.push(head);
      idx += 1;
      continue;
    }

    // Collect maximal same-author chain: rev_0, gap_1, rev_1, ..., gap_k, rev_k
    const chainRevs: RevGroup[] = [head];
    const chainGaps: TextNode[] = [];
    let scan = idx + 1;
    while (scan + 1 < passB1.length) {
      const gap = passB1[scan];
      const nextRev = passB1[scan + 1];
      if (
        gap.type === 'text' &&
        !gap.isProtected &&
        isShortClusterGlue(gap.text) &&
        nextRev.type === 'rev' &&
        nextRev.author === head.author
      ) {
        chainGaps.push(gap);
        chainRevs.push(nextRev);
        scan += 2;
      } else {
        break;
      }
    }

    if (chainRevs.length === 1) {
      passB2.push(head);
      idx += 1;
      continue;
    }

    const k = chainGaps.length;
    const totalChanged = chainRevs.reduce((sum, r) => sum + r.changedChars, 0);
    const totalGaps =
      chainRevs.reduce((sum, r) => sum + r.bridgedGapChars, 0) +
      chainGaps.reduce((sum, g) => sum + g.text.length, 0);

    if (k >= 2 && totalChanged >= 10 && totalGaps * 2 <= totalChanged) {
      let merged = chainRevs[0];
      for (let j = 0; j < k; j++) {
        merged = mergeGroupWithGapAndNext(merged, chainGaps[j], chainRevs[j + 1]);
      }
      passB2.push(merged);
    } else {
      const acc: CoalesceNode[] = [chainRevs[0]];
      for (let j = 0; j < k; j++) {
        const last = acc[acc.length - 1] as RevGroup;
        const gap = chainGaps[j];
        const nextRev = chainRevs[j + 1];
        if (canPairMerge(last, gap, nextRev)) {
          acc[acc.length - 1] = mergeGroupWithGapAndNext(last, gap, nextRev);
        } else {
          acc.push(gap, nextRev);
        }
      }
      passB2.push(...acc);
    }

    idx = scan;
  }

  // Emit final CoalescedSegments and CoalescedRevisionMeta records
  const segments: CoalescedSegment[] = [];
  const revisions: CoalescedRevisionMeta[] = [];

  for (const node of passB2) {
    if (node.type === 'text') {
      for (const part of node.parts) {
        segments.push({
          text: part.text,
          commentIds: [...part.commentIds],
          rPrXml: part.rPrXml,
        });
      }
      continue;
    }

    const hasOrig = node.originalText.length > 0;
    const hasSug = node.suggestedText.length > 0;
    if (!hasOrig && !hasSug) continue;

    const kind: CoalescedRevisionMeta['kind'] =
      hasOrig && hasSug ? 'replace' : hasOrig ? 'delete' : 'insert';
    const revId = options.nextRevId();

    revisions.push({
      id: revId,
      kind,
      author: node.author,
      date: node.date,
      originalText: node.originalText,
      suggestedText: node.suggestedText,
    });

    if (kind === 'insert') {
      segments.push({
        text: options.insertionAnchorToken,
        commentIds: [...node.insertCommentIds],
        revisionId: revId,
        rPrXml: node.firstInsRPrXml,
      });
    } else {
      for (const part of node.originalParts) {
        segments.push({
          text: part.text,
          commentIds: [...part.commentIds],
          revisionId: revId,
          rPrXml: part.rPrXml,
        });
      }
    }
  }

  return { segments, revisions };
}

interface ParsedBlockLike {
  index: number;
  kind: string;
  headingLevel?: number;
  previewText: string;
  rawXml: string;
  hasExplicitBreakAfter: boolean;
  hasPageBreakBefore?: boolean;
  hasPageBreakAfter?: boolean;
  sectionBreakXml?: string;
  segments: Array<{
    text: string;
    commentIds: string[];
    revisionId?: string;
    rPrXml?: string;
  }>;
  hasReviewMarkup?: boolean;
}

interface ParsedRevisionLike {
  id: string;
  kind: 'delete' | 'insert' | 'replace';
  author: string;
  date: string;
  originalText: string;
  suggestedText: string;
}

/**
 * Re-coalesces revisions on an already-parsed block list + revisionsMap
 * (used by legacy OLE2 binary .doc parsing).
 */
export function coalesceParsedBlocksRevisions<
  B extends ParsedBlockLike,
  R extends ParsedRevisionLike,
>(
  blocks: B[],
  revisionsMap: Record<string, R>,
  options: {
    insertionAnchorToken: string;
    idPrefix: string;
    rebuildRawXml?: (block: B, text: string) => string;
  },
): B[] {
  if (Object.keys(revisionsMap).length === 0) return blocks;

  interface BlockItem {
    block: B;
    tokens: ParagraphToken[];
    paraMarkRevision?: ParaMarkRevision;
  }

  const items: BlockItem[] = blocks.map((block) => {
    const tokens: ParagraphToken[] = [];
    const seenInsIds = new Set<string>();
    const seenDelReplaceIds = new Set<string>();

    for (const seg of block.segments) {
      if (seg.revisionId && revisionsMap[seg.revisionId]) {
        const rev = revisionsMap[seg.revisionId];
        if (rev.kind === 'insert') {
          if (!seenInsIds.has(rev.id)) {
            seenInsIds.add(rev.id);
            tokens.push({
              kind: 'ins',
              text: rev.suggestedText,
              commentIds: [...seg.commentIds],
              rPrXml: seg.rPrXml,
              author: rev.author,
              date: rev.date,
            });
          }
          continue;
        }
        if (rev.kind === 'delete') {
          tokens.push({
            kind: 'del',
            text: seg.text,
            commentIds: [...seg.commentIds],
            rPrXml: seg.rPrXml,
            author: rev.author,
            date: rev.date,
          });
          continue;
        }
        // replace: emit del for this segment, plus ins once at the first segment
        tokens.push({
          kind: 'del',
          text: seg.text,
          commentIds: [...seg.commentIds],
          rPrXml: seg.rPrXml,
          author: rev.author,
          date: rev.date,
        });
        if (!seenDelReplaceIds.has(rev.id) && rev.suggestedText) {
          seenDelReplaceIds.add(rev.id);
          tokens.push({
            kind: 'ins',
            text: rev.suggestedText,
            commentIds: [...seg.commentIds],
            rPrXml: seg.rPrXml,
            author: rev.author,
            date: rev.date,
          });
        }
        continue;
      }

      const parts = seg.text.split(PROTECTED_TOKEN_SPLIT_RE);
      for (const part of parts) {
        if (!part) continue;
        tokens.push({
          kind: 'text',
          text: part,
          commentIds: [...seg.commentIds],
          rPrXml: seg.rPrXml,
          isProtected: PROTECTED_TOKEN_RE.test(part),
        });
      }
    }

    return { block, tokens };
  });

  const stitched = stitchParagraphTokenBlocks(items, {
    isNormalParagraph: (it) => it.block.kind === 'paragraph',
    getTokens: (it) => it.tokens,
    setTokens: (it, tokens) => {
      it.tokens = tokens;
    },
    getParaMarkRevision: (it) => it.paraMarkRevision,
    setParaMarkRevision: (it, rev) => {
      it.paraMarkRevision = rev;
    },
    hasPageBreakBefore: (it) => Boolean(it.block.hasPageBreakBefore),
    hasPageBreakAfter: (it) => Boolean(it.block.hasPageBreakAfter || it.block.hasExplicitBreakAfter),
    hasSectionBreak: (it) => Boolean(it.block.sectionBreakXml),
    copyTrailingBreakProps: (from, to) => {
      to.block.hasExplicitBreakAfter = from.block.hasExplicitBreakAfter;
      to.block.hasPageBreakAfter = from.block.hasPageBreakAfter;
      to.block.sectionBreakXml = from.block.sectionBreakXml;
    },
    markReviewMarkup: (it) => {
      it.block.hasReviewMarkup = true;
    },
  });

  for (const key of Object.keys(revisionsMap)) {
    delete revisionsMap[key];
  }

  let revCounter = 1;
  const resultBlocks: B[] = [];
  for (let i = 0; i < stitched.length; i++) {
    const it = stitched[i];
    const block = it.block;
    block.index = i;
    if (block.kind === 'paragraph' || block.kind === 'heading') {
      const { segments, revisions } = coalesceParagraphTokens(it.tokens, {
        insertionAnchorToken: options.insertionAnchorToken,
        nextRevId: () => `${options.idPrefix}${revCounter++}`,
      });
      block.segments = segments;
      for (const rev of revisions) {
        revisionsMap[rev.id] = rev as R;
      }
      const nextText = segments.map((s) => s.text).join('').trim();
      block.previewText = nextText;
      if (options.rebuildRawXml) {
        block.rawXml = options.rebuildRawXml(block, nextText);
      }
    }
    resultBlocks.push(block);
  }

  return resultBlocks;
}
