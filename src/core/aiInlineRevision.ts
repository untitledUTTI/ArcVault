import { diffWordsWithSpace } from 'diff';
import { callAiChat } from './aiGateway';
import { runConsistencyCheck } from './consistencyChecker';
import { assembleBuilder } from './phrasebank/builderFormat';
import {
  ACADEMIC_VERBS,
  ALL_SECTIONS,
  CONNECTING_WORDS_MATRIX,
  EVERYDAY_TO_ACADEMIC,
} from './phrasebank/data';
import { INTENT_SYNONYMS, searchModules } from './phrasebank/search';
import type { FilterState, PhraseBuilder } from './phrasebank/types';
import {
  applyOfflineSkillsToText,
  composeSystemPromptWithSkillsAsync,
} from './skillRegistry';
import type {
  AiPrivacyPolicy,
  AnnotationItem,
  AppSettings,
  CitationSidecarEntry,
  ConsistencyIssue,
  EditorFormat,
} from '../types/archive';

export type InlineRevisionStage =
  | 'skills'
  | 'phrasebank'
  | 'constraints'
  | 'coherence';

export interface RelativeHighlightSpan {
  start: number;
  end: number;
}

export interface PhrasebankCandidateBundle {
  matchedPhrases: string[];
  builderSentences: string[];
  everydayUpgrades: string[];
  academicVerbs: string[];
  connectors: string[];
  isLikelyCompatible: boolean;
}

export interface AiInlineRevisionParams {
  fullText: string;
  targetFrom: number;
  targetTo: number;
  containerFrom: number;
  containerTo: number;
  isSubParagraphSelection: boolean;
  format: EditorFormat;
  settings: AppSettings;
  policy: AiPrivacyPolicy;
  annotations: AnnotationItem[];
  citationsSidecar?: CitationSidecarEntry[];
  userInstruction?: string;
  onStageChange?: (stage: InlineRevisionStage) => void;
  randomFn?: () => number;
}

export interface AiInlineRevisionResult {
  originalTargetText: string;
  revisedTargetText: string;
  originalContainerText: string;
  revisedContainerText: string;
  originalHighlightSpans: RelativeHighlightSpan[];
  revisedHighlightSpans: RelativeHighlightSpan[];
  matchedAnnotationIds: string[];
  appliedSkillNames: string[];
  phrasebankUsed: boolean;
  phrasebankFallback: boolean;
  phrasebankReason: string;
  coherencePassed: boolean;
  coherenceNotes: string[];
  retriesUsed: number;
  source: 'cloud' | 'ollama' | 'offline-smart';
}

const DEFAULT_PB_FILTER: FilterState = {
  tone: 'all',
  tense: 'all',
  coreOnly: false,
};

/**
 * Finds all open annotations/revisions overlapping [from, to].
 */
export function collectOverlappingOpenAnnotations(
  annotations: AnnotationItem[],
  from: number,
  to: number,
): AnnotationItem[] {
  return annotations.filter((ann) => {
    if (ann.status !== 'open') return false;
    const aStart = Math.min(ann.anchorStart, ann.anchorEnd);
    const aEnd = Math.max(ann.anchorStart, ann.anchorEnd);
    if (aStart === aEnd) {
      return aStart >= from && aStart <= to;
    }
    return aStart < to && aEnd > from;
  });
}

function hasLatinWords(text: string): boolean {
  return /[A-Za-z]{2,}/.test(text);
}

function isPrimarilyChinese(text: string): boolean {
  const cjk = (text.match(/[\u4e00-\u9fff]/g) ?? []).length;
  const latin = (text.match(/[A-Za-z]/g) ?? []).length;
  return cjk > 0 && cjk >= latin * 0.4;
}

/**
 * Searches the built-in Academic Phrasebank corpus and executes randomized PhraseBuilder
 * assembly to produce candidate academic words and sentence skeletons.
 */
export function gatherPhrasebankCandidates(
  targetText: string,
  contextText: string,
  randomFn: () => number = Math.random,
): PhrasebankCandidateBundle {
  const combined = `${targetText}\n${contextText}`.toLowerCase();
  const terms: string[] = [];

  for (const key of Object.keys(INTENT_SYNONYMS)) {
    if (combined.includes(key)) {
      terms.push(key);
    }
  }

  const enTokens = combined
    .replace(/[^a-z0-9\s-]/g, ' ')
    .split(/\s+/)
    .filter((w) => w.length >= 4)
    .slice(0, 6);
  for (const t of enTokens) {
    if (!terms.includes(t)) terms.push(t);
  }

  const matchedPhrases: string[] = [];
  const seenPhrase = new Set<string>();
  const collectedBuilders: PhraseBuilder[] = [];
  const seenBuilderId = new Set<string>();

  for (const term of terms.slice(0, 4)) {
    const bundle = searchModules(ALL_SECTIONS, term, DEFAULT_PB_FILTER, ['sections', 'functions']);
    for (const grp of bundle.groups.slice(0, 3)) {
      for (const p of grp.phrases.slice(0, 3)) {
        if (!seenPhrase.has(p.en)) {
          seenPhrase.add(p.en);
          matchedPhrases.push(p.en);
        }
      }
    }
    for (const sec of ALL_SECTIONS) {
      for (const mv of sec.moves) {
        if (!mv.builders?.length) continue;
        const moveText = `${mv.titleCn} ${mv.titleEn}`.toLowerCase();
        if (moveText.includes(term) || mv.phrases.some((p) => p.en.toLowerCase().includes(term))) {
          for (const b of mv.builders) {
            if (!seenBuilderId.has(b.id)) {
              seenBuilderId.add(b.id);
              collectedBuilders.push(b);
            }
          }
        }
      }
    }
  }

  // Fallback to general academic builders if search yielded none
  if (collectedBuilders.length === 0) {
    for (const sec of ALL_SECTIONS) {
      for (const mv of sec.moves) {
        for (const b of mv.builders ?? []) {
          if (!seenBuilderId.has(b.id)) {
            seenBuilderId.add(b.id);
            collectedBuilders.push(b);
            if (collectedBuilders.length >= 4) break;
          }
        }
        if (collectedBuilders.length >= 4) break;
      }
      if (collectedBuilders.length >= 4) break;
    }
  }

  // Randomly assemble sentences using PhraseBuilder + assembleBuilder
  const builderSentences: string[] = [];
  const samplePool = [...collectedBuilders];
  for (let i = 0; i < Math.min(3, samplePool.length); i++) {
    const pickIdx = Math.floor(randomFn() * samplePool.length);
    const builder = samplePool.splice(pickIdx, 1)[0];
    if (!builder) continue;
    const indices = builder.columns.map((col) =>
      col.options.length > 0 ? Math.floor(randomFn() * col.options.length) : 0,
    );
    const assembled = assembleBuilder(builder.columns, indices);
    if (assembled && !builderSentences.includes(assembled)) {
      builderSentences.push(assembled);
    }
  }

  const everydayUpgrades: string[] = [];
  for (const row of EVERYDAY_TO_ACADEMIC) {
    const base = row.everyday
      .replace(/\s*\(of doing\)/i, '')
      .split('/')[0]
      .trim()
      .toLowerCase();
    if (base && targetText.toLowerCase().includes(base)) {
      everydayUpgrades.push(`${row.everyday} -> ${row.academic}`);
    }
    if (everydayUpgrades.length >= 6) break;
  }

  const academicVerbs = ACADEMIC_VERBS.slice(0, 6).map(
    (v) => `${v.labelCn}: ${v.verbs.slice(0, 5).join(', ')}`,
  );
  const connectors = CONNECTING_WORDS_MATRIX.slice(0, 4).map(
    (c) => `${c.relationCn}: ${c.acrossSentences.slice(0, 3).join(', ')}`,
  );

  const isSingleShortToken =
    targetText.trim().split(/\s+/).length <= 1 && targetText.trim().length <= 12;
  const isLikelyCompatible =
    !isPrimarilyChinese(targetText) &&
    hasLatinWords(targetText) &&
    (!isSingleShortToken || everydayUpgrades.length > 0);

  return {
    matchedPhrases: matchedPhrases.slice(0, 6),
    builderSentences,
    everydayUpgrades,
    academicVerbs,
    connectors,
    isLikelyCompatible,
  };
}

function buildAnnotationConstraintsBlock(anns: AnnotationItem[]): string {
  if (anns.length === 0) return '无重合批注或修订。';
  return anns
    .map((ann, idx) => {
      const kind =
        ann.type === 'comment'
          ? '批注 (Comment)'
          : `修订 (${ann.revisionKind ?? 'replace'})`;
      const lines = [
        `[强制约束 #${idx + 1}] ${kind} · 作者: ${ann.author}`,
        `- 锚定原文片段: "${ann.originalText}"`,
      ];
      if (ann.commentText?.trim()) {
        lines.push(`- 批注要求: ${ann.commentText.trim()}`);
      }
      if (ann.suggestedText !== undefined) {
        lines.push(
          ann.revisionKind === 'delete'
            ? `- 修订要求: 删除 "${ann.originalText}"`
            : `- 修订建议改为: "${ann.suggestedText}"`,
        );
      }
      if (ann.replies.length > 0) {
        lines.push(
          `- 补充讨论回复:\n${ann.replies.map((r) => `  * ${r.author}: ${r.text}`).join('\n')}`,
        );
      }
      return lines.join('\n');
    })
    .join('\n\n');
}

function extractTokens(text: string, regex: RegExp): string[] {
  return Array.from(text.matchAll(regex)).map((m) => m[0]);
}

function checkDeterministicCoherence(params: {
  fullOriginalText: string;
  targetFrom: number;
  targetTo: number;
  originalTargetText: string;
  candidateTargetText: string;
  citationsSidecar: CitationSidecarEntry[];
  isZhLocale: boolean;
}): { passed: boolean; notes: string[] } {
  const {
    fullOriginalText,
    targetFrom,
    targetTo,
    originalTargetText,
    candidateTargetText,
    citationsSidecar,
    isZhLocale,
  } = params;
  const notes: string[] = [];

  if (!candidateTargetText.trim()) {
    notes.push(isZhLocale ? '生成文本为空。' : 'Generated text is empty.');
    return { passed: false, notes };
  }

  // 1. Preserve Zotero / EndNote citation tokens present in original selection
  const citRegex = /\[@(?:zotero|endnote):\d{3}\]/g;
  for (const tok of extractTokens(originalTargetText, citRegex)) {
    if (!candidateTargetText.includes(tok)) {
      notes.push(
        isZhLocale
          ? `缺少原文献占位符 ${tok}`
          : `Missing original citation placeholder ${tok}`,
      );
    }
  }

  // 2. Preserve LaTeX \cite / \ref tokens
  const texRefRegex = /\\(?:cite|ref|eqref|label)\{[^}]+\}/g;
  for (const tok of extractTokens(originalTargetText, texRefRegex)) {
    if (!candidateTargetText.includes(tok)) {
      notes.push(
        isZhLocale
          ? `缺少原 LaTeX 引用标记 ${tok}`
          : `Missing original LaTeX reference ${tok}`,
      );
    }
  }

  // 3. Inline math parity inside candidate
  const stripped = candidateTargetText.replace(/\$\$[\s\S]*?\$\$/g, '');
  const singleDollars = (stripped.match(/(?<!\\)\$/g) ?? []).length;
  if (singleDollars % 2 !== 0) {
    notes.push(
      isZhLocale
        ? '修改后行内公式定界符 $ 未成对闭合。'
        : 'Unbalanced inline math $ delimiters in candidate.',
    );
  }

  // 4. Consistency check delta against full document
  const baselineIssues = runConsistencyCheck(fullOriginalText, citationsSidecar);
  const spliced =
    fullOriginalText.slice(0, targetFrom) +
    candidateTargetText +
    fullOriginalText.slice(targetTo);
  const nextIssues = runConsistencyCheck(spliced, citationsSidecar);

  const baselineKeys = new Set(baselineIssues.map((i: ConsistencyIssue) => `${i.category}:${i.title}`));
  const introduced = nextIssues.filter(
    (i) => i.severity === 'error' && !baselineKeys.has(`${i.category}:${i.title}`),
  );
  for (const issue of introduced) {
    notes.push(`${issue.title}: ${issue.detail}`);
  }

  // 5. Boundary punctuation sanity
  const beforeChar = targetFrom > 0 ? fullOriginalText[targetFrom - 1] : '';
  const afterChar = targetTo < fullOriginalText.length ? fullOriginalText[targetTo] : '';
  const firstNext = candidateTargetText.trimStart()[0] ?? '';
  const lastNext = candidateTargetText.trimEnd().slice(-1);
  if (/[。！？.!?]/.test(beforeChar) && /^[,;，；、]/.test(firstNext)) {
    notes.push(
      isZhLocale
        ? '修改开头出现多余句首标点，与前文衔接不连贯。'
        : 'Leading punctuation clashes with preceding sentence end.',
    );
  }
  if (/^[。！？.!?]/.test(afterChar) && /[。！？.!?]$/.test(lastNext)) {
    notes.push(
      isZhLocale
        ? '修改结尾标点与紧随其后的句末标点重复。'
        : 'Trailing punctuation duplicates following sentence terminator.',
    );
  }

  return { passed: notes.length === 0, notes };
}

function parseJsonAiResponse(
  raw: string,
  fallbackUsedPb: boolean,
): { revisedText: string; usedPhrasebank: boolean; phrasebankReason: string } {
  const cleaned = raw.trim();
  const fenceMatch = cleaned.match(/```(?:json)?\s*([\s\S]*?)```/i);
  const jsonCandidate = fenceMatch ? fenceMatch[1].trim() : cleaned;
  const firstBrace = jsonCandidate.indexOf('{');
  const lastBrace = jsonCandidate.lastIndexOf('}');
  if (firstBrace >= 0 && lastBrace > firstBrace) {
    try {
      const parsed = JSON.parse(jsonCandidate.slice(firstBrace, lastBrace + 1)) as {
        revisedText?: string;
        usedPhrasebank?: boolean;
        phrasebankReason?: string;
      };
      if (typeof parsed.revisedText === 'string' && parsed.revisedText.trim()) {
        return {
          revisedText: parsed.revisedText.trim(),
          usedPhrasebank:
            typeof parsed.usedPhrasebank === 'boolean'
              ? parsed.usedPhrasebank
              : fallbackUsedPb,
          phrasebankReason:
            typeof parsed.phrasebankReason === 'string'
              ? parsed.phrasebankReason.trim()
              : '',
        };
      }
    } catch {
      // fall through to plain-text parsing
    }
  }
  return {
    revisedText: cleaned,
    usedPhrasebank: fallbackUsedPb,
    phrasebankReason: '',
  };
}

function computeRelativeHighlightSpans(params: {
  originalContainerText: string;
  revisedContainerText: string;
  targetOffsetInContainer: number;
  originalTargetText: string;
  revisedTargetText: string;
  isSubParagraphSelection: boolean;
}): {
  originalHighlightSpans: RelativeHighlightSpan[];
  revisedHighlightSpans: RelativeHighlightSpan[];
} {
  const {
    targetOffsetInContainer,
    originalTargetText,
    revisedTargetText,
    isSubParagraphSelection,
  } = params;

  if (isSubParagraphSelection) {
    return {
      originalHighlightSpans: [
        {
          start: targetOffsetInContainer,
          end: targetOffsetInContainer + originalTargetText.length,
        },
      ],
      revisedHighlightSpans: [
        {
          start: targetOffsetInContainer,
          end: targetOffsetInContainer + revisedTargetText.length,
        },
      ],
    };
  }

  const diffs = diffWordsWithSpace(originalTargetText, revisedTargetText);
  const origSpans: RelativeHighlightSpan[] = [];
  const revSpans: RelativeHighlightSpan[] = [];
  let origCursor = targetOffsetInContainer;
  let revCursor = targetOffsetInContainer;

  for (const part of diffs) {
    if (part.removed) {
      if (part.value.trim().length > 0) {
        origSpans.push({ start: origCursor, end: origCursor + part.value.length });
      }
      origCursor += part.value.length;
    } else if (part.added) {
      if (part.value.trim().length > 0) {
        revSpans.push({ start: revCursor, end: revCursor + part.value.length });
      }
      revCursor += part.value.length;
    } else {
      origCursor += part.value.length;
      revCursor += part.value.length;
    }
  }

  return {
    originalHighlightSpans: origSpans,
    revisedHighlightSpans: revSpans,
  };
}

function buildOfflineFallbackRevision(params: {
  originalTargetText: string;
  overlappingAnns: AnnotationItem[];
  pbCandidates: PhrasebankCandidateBundle;
  appliedSkills: Awaited<ReturnType<typeof composeSystemPromptWithSkillsAsync>>['appliedSkills'];
  isZhLocale: boolean;
}): {
  revisedText: string;
  usedPhrasebank: boolean;
  phrasebankReason: string;
} {
  const { originalTargetText, overlappingAnns, pbCandidates, appliedSkills, isZhLocale } = params;
  let nextText = originalTargetText;

  // 1. Honor explicit revision suggestions first
  for (const ann of overlappingAnns) {
    if (ann.type === 'revision') {
      if (ann.revisionKind === 'delete' && ann.originalText && nextText.includes(ann.originalText)) {
        nextText = nextText.replace(ann.originalText, '');
      } else if (ann.suggestedText !== undefined && ann.originalText && nextText.includes(ann.originalText)) {
        nextText = nextText.replace(ann.originalText, ann.suggestedText);
      }
    }
  }

  // 2. Apply enabled offline skills
  nextText = applyOfflineSkillsToText(nextText, appliedSkills);

  // 3. Try Academic Phrasebank everyday-to-academic replacement if English-compatible
  let usedPhrasebank = false;
  let phrasebankReason = isZhLocale
    ? '当前语境/语种未适配内置英文学术句库句式，已自由优化。'
    : 'Built-in English Academic Phrasebank frames did not fit this selection; composed freely.';

  if (pbCandidates.isLikelyCompatible) {
    for (const row of EVERYDAY_TO_ACADEMIC) {
      const base = row.everyday.replace(/\s*\(of doing\)/i, '').split('/')[0].trim();
      const targetForm = row.academic.split('/')[0].trim();
      if (base && targetForm) {
        const re = new RegExp(`\\b${base.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\b`, 'gi');
        if (re.test(nextText)) {
          nextText = nextText.replace(re, targetForm);
          usedPhrasebank = true;
          phrasebankReason = isZhLocale
            ? '已结合内置学术句库词汇进行学术化替换。'
            : 'Applied Academic Phrasebank scholarly vocabulary upgrade.';
        }
      }
    }
  }

  // Clean extra spacing caused by deletion/substitution
  nextText = nextText.replace(/[ \t]{2,}/g, ' ').trim() || originalTargetText;

  return {
    revisedText: nextText,
    usedPhrasebank,
    phrasebankReason,
  };
}

/**
 * Executes the full AI Smart Inline Revision pipeline:
 * 1. Load all enabled Skills (full SKILL.md on demand)
 * 2. Search Academic Phrasebank & randomly assemble candidate builder frames (or fall back & notify)
 * 3. Enforce all overlapping open annotations & revisions
 * 4. Run consistency + context coherence verification with auto-retry (<= 2 retries)
 */
export async function runAiInlineRevisionPipeline(
  params: AiInlineRevisionParams,
): Promise<AiInlineRevisionResult> {
  const {
    fullText,
    targetFrom,
    targetTo,
    containerFrom,
    containerTo,
    isSubParagraphSelection,
    format,
    settings,
    policy,
    annotations,
    citationsSidecar = [],
    userInstruction = '',
    onStageChange,
    randomFn = Math.random,
  } = params;

  const isZhLocale = settings.locale === 'zh-CN';
  const originalTargetText = fullText.slice(targetFrom, targetTo);
  const originalContainerText = fullText.slice(containerFrom, containerTo);
  const targetOffsetInContainer = Math.max(0, targetFrom - containerFrom);

  const beforeContext = fullText.slice(Math.max(0, targetFrom - 420), targetFrom);
  const afterContext = fullText.slice(targetTo, Math.min(fullText.length, targetTo + 420));

  // Stage 1: Skills
  onStageChange?.('skills');
  const { appliedSkills } = await composeSystemPromptWithSkillsAsync(
    '',
    settings.skills,
    'rewrite',
  );

  // Stage 2: Phrasebank + Random Builder
  onStageChange?.('phrasebank');
  const pbCandidates = gatherPhrasebankCandidates(
    originalTargetText,
    `${beforeContext}\n${afterContext}`,
    randomFn,
  );

  // Stage 3: Overlapping annotations & revisions
  onStageChange?.('constraints');
  const overlappingAnns = collectOverlappingOpenAnnotations(
    annotations,
    targetFrom,
    targetTo,
  );
  const matchedAnnotationIds = overlappingAnns.map((a) => a.id);
  const constraintsBlock = buildAnnotationConstraintsBlock(overlappingAnns);

  const systemPrompt = [
    'You are ArcVault (文溯) Academic Precision Editor performing an inline replacement inside an existing document.',
    `Document format: ${format.toUpperCase()}. Preserve original language (${isPrimarilyChinese(originalTargetText) ? 'Chinese' : 'English/Mixed'}), citations ([@zotero:NNN], [@endnote:NNN], \\cite{}, \\ref{}), and LaTeX math ($...$, $$...$$).`,
    'Rules:',
    '1. Strictly follow EVERY enabled Skill instruction attached in the system prompt.',
    '2. Evaluate the provided Built-in Academic Phrasebank words/frames and randomly assembled PhraseBuilder skeletons. If appropriate for the language, register, and granularity, incorporate/adapt them (`"usedPhrasebank": true`). If unsuitable (e.g., Chinese-only context where English frames clash, single domain term, or overly narrow span), explicitly abandon them and compose freely (`"usedPhrasebank": false`) with a brief `phrasebankReason`.',
    '3. Meticulously satisfy EVERY overlapping open annotation and revision requirement listed below—do not miss any detail.',
    '4. Ensure seamless grammatical, terminological, and logical coherence with the preceding and following context.',
    '5. Output ONLY a JSON object: {"revisedText":"<replacement text matching ONLY the selected target span>","usedPhrasebank":true|false,"phrasebankReason":"<brief reason>"}',
  ].join('\n');

  const buildUserPrompt = (retryFeedback?: string[]) =>
    [
      `[前文上下文 / Preceding Context]\n${beforeContext || '(文章开头)'}`,
      `\n[待修改选中原文 / Target Selection]\n${originalTargetText}`,
      `\n[后文上下文 / Following Context]\n${afterContext || '(文章结尾)'}`,
      userInstruction.trim()
        ? `\n[用户附加微调要求 / User Tweak]\n${userInstruction.trim()}`
        : '',
      `\n[内置学术句库检索与随机拼句候选 / Phrasebank & Random Builder Candidates]\n- 匹配句库句式: ${pbCandidates.matchedPhrases.join(' | ') || '无'}\n- 随机拼句器组合骨架: ${pbCandidates.builderSentences.join(' | ') || '无'}\n- 口语升级词汇: ${pbCandidates.everydayUpgrades.join(' | ') || '无'}\n- 学术动词/连接词参考: ${[...pbCandidates.academicVerbs.slice(0, 3), ...pbCandidates.connectors.slice(0, 2)].join(' | ')}`,
      `\n[批注与修订强约束 / Mandatory Annotation & Revision Constraints]\n${constraintsBlock}`,
      retryFeedback && retryFeedback.length > 0
        ? `\n[上轮连贯性/约束检验未通过，请逐项修复后重新输出]\n- ${retryFeedback.join('\n- ')}`
        : '',
    ]
      .filter(Boolean)
      .join('\n');

  let finalRevisedTarget = originalTargetText;
  let usedPhrasebank = false;
  let phrasebankReason = '';
  let appliedSkillNames = appliedSkills.map((s) => s.slug);
  let source: 'cloud' | 'ollama' | 'offline-smart' = 'offline-smart';
  let coherenceNotes: string[] = [];
  let coherencePassed = true;
  let retriesUsed = 0;

  const maxRetries = 2;
  let retryFeedback: string[] | undefined;

  for (let attempt = 0; attempt <= maxRetries; attempt++) {
    const res = await callAiChat({
      settings,
      policy,
      systemPrompt,
      userPrompt: buildUserPrompt(retryFeedback),
      taskType: 'rewrite',
      allowNetworkFallback: true,
      skipPhrasebankGuide: true,
      fallback: () => {
        const off = buildOfflineFallbackRevision({
          originalTargetText,
          overlappingAnns,
          pbCandidates,
          appliedSkills,
          isZhLocale,
        });
        return JSON.stringify(off);
      },
    });

    source = res.source;
    if (res.appliedSkillNames.length > 0) {
      appliedSkillNames = res.appliedSkillNames;
    }

    const parsed = parseJsonAiResponse(
      res.text,
      pbCandidates.isLikelyCompatible,
    );
    finalRevisedTarget = parsed.revisedText;
    usedPhrasebank = parsed.usedPhrasebank;
    phrasebankReason =
      parsed.phrasebankReason ||
      (usedPhrasebank
        ? isZhLocale
          ? '已参考内置学术句库句式优化表达。'
          : 'Adapted Academic Phrasebank patterns.'
        : isZhLocale
          ? '当前语境不适合套用学术句库固定句式，AI 已自由发挥生成。'
          : 'Academic Phrasebank frames did not fit this selection; composed freely.');

    // Stage 4: Coherence & consistency check
    onStageChange?.('coherence');
    const detCheck = checkDeterministicCoherence({
      fullOriginalText: fullText,
      targetFrom,
      targetTo,
      originalTargetText,
      candidateTargetText: finalRevisedTarget,
      citationsSidecar,
      isZhLocale,
    });

    const combinedNotes = [...detCheck.notes];

    // If deterministic checks pass and using an active LLM, run a lightweight semantic coherence audit
    if (detCheck.passed && source !== 'offline-smart') {
      try {
        const auditRes = await callAiChat({
          settings,
          policy,
          skipSkills: true,
          skipPhrasebankGuide: true,
          systemPrompt:
            'You are a strict academic coherence & constraint auditor. Check if the candidate replacement connects coherently with surrounding context and satisfies all mandatory annotation/revision constraints. Reply ONLY JSON: {"passed":true|false,"issues":["..."]}',
          userPrompt: [
            `Preceding: ${beforeContext.slice(-200)}`,
            `Original: ${originalTargetText}`,
            `Candidate: ${finalRevisedTarget}`,
            `Following: ${afterContext.slice(0, 200)}`,
            `Constraints:\n${constraintsBlock}`,
          ].join('\n\n'),
          fallback: () => JSON.stringify({ passed: true, issues: [] }),
        });
        const auditJsonMatch = auditRes.text.match(/\{[\s\S]*\}/);
        if (auditJsonMatch) {
          const auditParsed = JSON.parse(auditJsonMatch[0]) as {
            passed?: boolean;
            issues?: string[];
          };
          if (auditParsed.passed === false && Array.isArray(auditParsed.issues)) {
            combinedNotes.push(...auditParsed.issues.filter((x) => typeof x === 'string' && x.trim()));
          }
        }
      } catch {
        // Keep deterministic pass if audit call fails transiently
      }
    }

    coherenceNotes = combinedNotes;
    coherencePassed = combinedNotes.length === 0;

    if (coherencePassed || source === 'offline-smart' || attempt === maxRetries) {
      retriesUsed = attempt;
      break;
    }

    retryFeedback = combinedNotes;
    retriesUsed = attempt + 1;
  }

  const revisedContainerText =
    originalContainerText.slice(0, targetOffsetInContainer) +
    finalRevisedTarget +
    originalContainerText.slice(targetOffsetInContainer + originalTargetText.length);

  const { originalHighlightSpans, revisedHighlightSpans } = computeRelativeHighlightSpans({
    originalContainerText,
    revisedContainerText,
    targetOffsetInContainer,
    originalTargetText,
    revisedTargetText: finalRevisedTarget,
    isSubParagraphSelection,
  });

  return {
    originalTargetText,
    revisedTargetText: finalRevisedTarget,
    originalContainerText,
    revisedContainerText,
    originalHighlightSpans,
    revisedHighlightSpans,
    matchedAnnotationIds,
    appliedSkillNames,
    phrasebankUsed: usedPhrasebank,
    phrasebankFallback: !usedPhrasebank,
    phrasebankReason,
    coherencePassed,
    coherenceNotes,
    retriesUsed,
    source,
  };
}
