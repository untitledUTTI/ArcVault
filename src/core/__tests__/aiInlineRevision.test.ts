import { describe, expect, it } from 'vitest';
import {
  collectOverlappingOpenAnnotations,
  gatherPhrasebankCandidates,
  runAiInlineRevisionPipeline,
} from '../aiInlineRevision';
import {
  getCycleActionLabelKey,
  inspectSelectionCycle,
  resolveContainerBlockRange,
} from '../selectionScope';
import { BUILTIN_SKILLS } from '../skillRegistry';
import { resolveInlineAuraPalette } from '../../components/AiInlineRevisionCard';
import type { AnnotationItem, AppSettings } from '../../types/archive';

const BASE_SETTINGS: AppSettings = {
  theme: 'light',
  locale: 'zh-CN',
  commentColor: '#2563eb',
  revisionColor: '#dc2626',
  defaultBackupFormat: 'both',
  autoBackup: {
    enabled: true,
    debounceMinutes: 3,
    dailyTime: '23:00',
    minCharChangeThreshold: 80,
  },
  aiProvider: 'offline-smart',
  aiEndpoint: 'http://localhost:11434/v1',
  aiModel: 'qwen2.5:14b',
  aiApiKey: '',
  aiInlineRevisionEnabled: true,
  skills: BUILTIN_SKILLS,
  watchDirectory: '',
  watchActive: false,
};

describe('selectionScope: smart expand/shrink cycle & container block resolution', () => {
  it('cycles word -> sentence -> paragraph -> H3 -> H2 -> H1 -> shrink-word -> sentence when inside H3', () => {
    const doc = [
      '# 第一章 绪论',
      '',
      '## 1.1 研究背景',
      '',
      '### 1.1.1 问题定义',
      '',
      'This method achieves strong accuracy on benchmarks. Furthermore, it reduces latency significantly.',
      '',
      'Second paragraph in subsection.',
      '',
      '## 1.2 下节内容',
      'Other content.',
    ].join('\n');

    const wordStart = doc.indexOf('accuracy');
    const anchor = { from: wordStart, to: wordStart + 'accuracy'.length };

    // Step 1: word -> expand to sentence
    const s1 = inspectSelectionCycle(doc, anchor, anchor, 'markdown');
    expect(s1.currentLevel).toBe('word');
    expect(s1.nextAction).toBe('expand-sentence');
    expect(getCycleActionLabelKey(s1.nextAction)).toBe('expandToSentence');
    expect(doc.slice(s1.nextRange.from, s1.nextRange.to)).toBe(
      'This method achieves strong accuracy on benchmarks.',
    );

    // Step 2: sentence -> expand to paragraph
    const s2 = inspectSelectionCycle(doc, anchor, s1.nextRange, 'markdown');
    expect(s2.currentLevel).toBe('sentence');
    expect(s2.nextAction).toBe('expand-paragraph');
    expect(doc.slice(s2.nextRange.from, s2.nextRange.to)).toBe(
      'This method achieves strong accuracy on benchmarks. Furthermore, it reduces latency significantly.',
    );

    // Step 3: paragraph -> expand to H3 (skipping absent H4)
    const s3 = inspectSelectionCycle(doc, anchor, s2.nextRange, 'markdown');
    expect(s3.currentLevel).toBe('paragraph');
    expect(s3.nextAction).toBe('expand-h3');
    expect(doc.slice(s3.nextRange.from, s3.nextRange.to)).toContain('### 1.1.1 问题定义');
    expect(doc.slice(s3.nextRange.from, s3.nextRange.to)).toContain('Second paragraph in subsection.');
    expect(doc.slice(s3.nextRange.from, s3.nextRange.to)).not.toContain('## 1.2 下节内容');

    // Step 4: H3 -> H2
    const s4 = inspectSelectionCycle(doc, anchor, s3.nextRange, 'markdown');
    expect(s4.currentLevel).toBe('heading-3');
    expect(s4.nextAction).toBe('expand-h2');

    // Step 5: H2 -> H1
    const s5 = inspectSelectionCycle(doc, anchor, s4.nextRange, 'markdown');
    expect(s5.currentLevel).toBe('heading-2');
    expect(s5.nextAction).toBe('expand-h1');

    // Step 6: H1 -> shrink back to initial anchor word
    const s6 = inspectSelectionCycle(doc, anchor, s5.nextRange, 'markdown');
    expect(s6.currentLevel).toBe('heading-1');
    expect(s6.nextAction).toBe('shrink-word');
    expect(s6.nextRange).toEqual(anchor);

    // Step 7: word -> loops back to sentence
    const s7 = inspectSelectionCycle(doc, anchor, s6.nextRange, 'markdown');
    expect(s7.nextAction).toBe('expand-sentence');
  });

  it('supports LaTeX sections and wraps sub-paragraph selections to their containing paragraph', () => {
    const tex = [
      '\\section{Introduction}',
      '\\subsection{Motivation}',
      'First sentence here. Second sentence follows.',
    ].join('\n');

    const wStart = tex.indexOf('sentence');
    const wEnd = wStart + 'sentence'.length;

    const cycle = inspectSelectionCycle(tex, { from: wStart, to: wEnd }, { from: wStart, to: wEnd }, 'latex');
    expect(cycle.availableSteps).toEqual(['word', 'sentence', 'paragraph', 'heading-2', 'heading-1']);

    const container = resolveContainerBlockRange(tex, wStart, wEnd, 'latex');
    expect(container.isSubParagraphSelection).toBe(true);
    expect(tex.slice(container.containerFrom, container.containerTo)).toBe(
      'First sentence here. Second sentence follows.',
    );
  });
});

describe('aiInlineRevision pipeline & theme palettes', () => {
  it('gathers phrasebank candidates and randomized builder skeletons', () => {
    const bundleEn = gatherPhrasebankCandidates(
      'Previous studies have shown a lot of limitations in this gap.',
      'In the introduction, we review prior literature.',
      () => 0.25,
    );
    expect(bundleEn.isLikelyCompatible).toBe(true);
    expect(bundleEn.builderSentences.length).toBeGreaterThan(0);
    expect(bundleEn.everydayUpgrades.some((u) => u.includes('a lot of'))).toBe(true);

    const bundleZh = gatherPhrasebankCandidates(
      '本文提出了一种多模态档案检索框架。',
      '引言部分介绍背景。',
      () => 0.5,
    );
    expect(bundleZh.isLikelyCompatible).toBe(false);
  });

  it('applies enabled skills, phrasebank upgrades, open annotation constraints & coherence checks', async () => {
    const fullText = [
      '# Methodology',
      '',
      'This method delves into a lot of data and achieves 92.5% accuracy.',
      '',
      'In conclusion, the model retains 92.5% accuracy.',
    ].join('\n');

    const target = 'This method delves into a lot of data';
    const targetFrom = fullText.indexOf(target);
    const targetTo = targetFrom + target.length;
    const container = resolveContainerBlockRange(fullText, targetFrom, targetTo, 'markdown');

    const annotations: AnnotationItem[] = [
      {
        id: 'rev_1',
        type: 'revision',
        revisionKind: 'replace',
        author: 'Reviewer',
        date: '2026-12-02',
        originalText: 'data',
        suggestedText: 'archival records',
        anchorStart: fullText.indexOf('data'),
        anchorEnd: fullText.indexOf('data') + 4,
        status: 'open',
        replies: [],
      },
      {
        id: 'cmt_resolved',
        type: 'comment',
        author: 'Author',
        date: '2026-12-02',
        commentText: 'Already resolved',
        originalText: 'method',
        anchorStart: targetFrom + 5,
        anchorEnd: targetFrom + 11,
        status: 'resolved',
        replies: [],
      },
    ];

    const overlapping = collectOverlappingOpenAnnotations(annotations, targetFrom, targetTo);
    expect(overlapping.map((a) => a.id)).toEqual(['rev_1']);

    const enabledSkills = BUILTIN_SKILLS.map((s) =>
      s.slug === 'humanizer' ? { ...s, enabled: true } : s,
    );

    const stages: string[] = [];
    const res = await runAiInlineRevisionPipeline({
      fullText,
      targetFrom,
      targetTo,
      containerFrom: container.containerFrom,
      containerTo: container.containerTo,
      isSubParagraphSelection: container.isSubParagraphSelection,
      format: 'markdown',
      settings: { ...BASE_SETTINGS, skills: enabledSkills },
      policy: 'cloud-or-local',
      annotations,
      onStageChange: (st) => stages.push(st),
      randomFn: () => 0.3,
    });

    expect(stages).toEqual(['skills', 'phrasebank', 'constraints', 'coherence']);
    expect(res.appliedSkillNames).toContain('humanizer');
    expect(res.matchedAnnotationIds).toEqual(['rev_1']);
    expect(res.revisedTargetText).toContain('archival records');
    expect(res.revisedTargetText.toLowerCase()).not.toContain('a lot of');
    expect(res.phrasebankUsed).toBe(true);
    expect(res.coherencePassed).toBe(true);
    expect(res.originalHighlightSpans.length).toBeGreaterThan(0);
    expect(res.revisedHighlightSpans.length).toBeGreaterThan(0);
  });

  it('notifies phrasebank fallback on Chinese-only context', async () => {
    const fullText = '实验结果表明该方法具有较好的鲁棒性。';
    const res = await runAiInlineRevisionPipeline({
      fullText,
      targetFrom: 0,
      targetTo: fullText.length,
      containerFrom: 0,
      containerTo: fullText.length,
      isSubParagraphSelection: false,
      format: 'markdown',
      settings: BASE_SETTINGS,
      policy: 'cloud-or-local',
      annotations: [],
    });
    expect(res.phrasebankFallback).toBe(true);
    expect(res.phrasebankReason.length).toBeGreaterThan(0);
  });

  it('resolves classic rainbow for light/dark and themed palettes for other themes', () => {
    expect(resolveInlineAuraPalette('light').mode).toBe('classic-rainbow');
    expect(resolveInlineAuraPalette('dark').mode).toBe('classic-rainbow');
    expect(resolveInlineAuraPalette('paper').mode).toBe('themed');
    expect(resolveInlineAuraPalette('m3-expressive').mode).toBe('themed');
    expect(resolveInlineAuraPalette('celestial-optics').mode).toBe('themed');
    expect(resolveInlineAuraPalette('weather-live').mode).toBe('themed');
  });
});
