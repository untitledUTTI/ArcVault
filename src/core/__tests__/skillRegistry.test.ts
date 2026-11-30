import { describe, expect, it } from 'vitest';
import {
  BUILTIN_SKILLS,
  applyOfflineSkillsToText,
  composeSystemPromptWithSkills,
  composeSystemPromptWithSkillsAsync,
  exportSkillAsMarkdown,
  loadSkillFullInstructions,
  parseSkillFileContent,
  resolveMergedSkills,
} from '../skillRegistry';

describe('AI Skill Registry, Loader & Execution Helpers', () => {
  it('provides curated academic de-AI & writing skills disabled by default', () => {
    const slugs = BUILTIN_SKILLS.map((s) => s.slug);
    expect(slugs).toEqual([
      'academic-humanizer',
      'anti-defensive-writing',
      'anti-defensive-writing-en',
      'humanizer',
      'humanizer-zh',
      'not-but-killer-cn',
      'not-but-killer-en',
      'peer-review-rebuttal-pro',
      'latex-citation-guardian',
    ]);
    expect(slugs).not.toContain('nature-science-concise');

    for (const s of BUILTIN_SKILLS) {
      expect(s.enabled).toBe(false);
      expect(s.instructions.length).toBeGreaterThan(40);
    }
  });

  it('merges persisted user toggles and custom skills cleanly without duplicates', () => {
    const partialSaved = [
      { ...BUILTIN_SKILLS[0], enabled: true },
      {
        id: 'skill_custom_1',
        slug: 'my-lab-style',
        name: 'Lab Style',
        description: 'Custom style',
        category: 'custom' as const,
        language: 'en' as const,
        instructions: 'Use crisp active verbs.',
        enabled: true,
        source: 'custom' as const,
      },
    ];

    const merged = resolveMergedSkills(partialSaved);
    expect(merged.length).toBe(BUILTIN_SKILLS.length + 1);
    expect(merged.find((s) => s.slug === BUILTIN_SKILLS[0].slug)?.enabled).toBe(true);
    expect(merged.find((s) => s.slug === BUILTIN_SKILLS[1].slug)?.enabled).toBe(false);
    expect(merged.find((s) => s.slug === 'my-lab-style')?.enabled).toBe(true);
  });

  it('parses SKILL.md YAML frontmatter, plain Markdown, and JSON bundles and round-trips exports', () => {
    const mdWithFm = `---
name: Academic Tone Shield
slug: academic-tone-shield
description: Remove hyped verbs in IEEE papers
category: de-ai
language: en
origin: community-repo
tags: [IEEE, de-ai]
---

1. Avoid "delve into" and "tapestry".
2. State empirical bounds clearly.`;

    const parsedFm = parseSkillFileContent(mdWithFm, 'academic-tone-shield.SKILL.md');
    expect(parsedFm).toHaveLength(1);
    expect(parsedFm[0].slug).toBe('academic-tone-shield');
    expect(parsedFm[0].category).toBe('de-ai');
    expect(parsedFm[0].language).toBe('en');
    expect(parsedFm[0].enabled).toBe(true);
    expect(parsedFm[0].instructions).toContain('Avoid "delve into"');

    const exported = exportSkillAsMarkdown(parsedFm[0]);
    const reimported = parseSkillFileContent(exported, 'exported.SKILL.md');
    expect(reimported[0].name).toBe('Academic Tone Shield');
    expect(reimported[0].instructions).toContain('empirical bounds');

    const plainMd = `# 清华论文降AI规范\n\n消除“综上所述”与翻译腔，保持公式原样。`;
    const parsedPlain = parseSkillFileContent(plainMd, 'thu-style.md');
    expect(parsedPlain).toHaveLength(1);
    expect(parsedPlain[0].name).toBe('清华论文降AI规范');
    expect(parsedPlain[0].enabled).toBe(true);

    const jsonBundle = JSON.stringify([
      {
        name: 'Custom JSON Humanizer',
        slug: 'json-humanizer',
        category: 'de-ai',
        language: 'zh-en',
        instructions: 'Replace filler words.',
      },
    ]);
    const parsedJson = parseSkillFileContent(jsonBundle, 'bundle.json');
    expect(parsedJson).toHaveLength(1);
    expect(parsedJson[0].slug).toBe('json-humanizer');
  });

  it('injects only enabled skills into system prompt and preserves citations/math in offline cleanup', () => {
    const skills = BUILTIN_SKILLS.map((s) =>
      s.slug === 'academic-humanizer' || s.slug === 'anti-defensive-writing'
        ? { ...s, enabled: true }
        : s,
    );

    const composed = composeSystemPromptWithSkills('Base system prompt.', skills);
    expect(composed.appliedSkills.map((s) => s.slug)).toEqual([
      'academic-humanizer',
      'anti-defensive-writing',
    ]);
    expect(composed.systemPrompt).toContain('[ACTIVE SKILLS — MANDATORY EXECUTION]');
    expect(composed.systemPrompt).toContain('academic-humanizer');
    expect(composed.systemPrompt).toContain('anti-defensive-writing');
    expect(composed.systemPrompt).not.toContain('peer-review-rebuttal-pro');

    const raw =
      '值得注意的是，[@zotero:001] 在一定程度上或许可以认为 $E = mc^2$ plays a crucial role in energy.';
    const cleaned = applyOfflineSkillsToText(raw, composed.appliedSkills);
    expect(cleaned).not.toContain('值得注意的是');
    expect(cleaned).not.toContain('在一定程度上或许可以认为');
    expect(cleaned).toContain('[@zotero:001]');
    expect(cleaned).toContain('$E = mc^2$');
  });

  it('keeps lightweight summary in registry and lazy-loads full upstream SKILL.md files on demand per task', async () => {
    for (const slug of [
      'academic-humanizer',
      'anti-defensive-writing',
      'anti-defensive-writing-en',
      'humanizer',
      'humanizer-zh',
      'not-but-killer-cn',
      'not-but-killer-en',
    ]) {
      const entry = BUILTIN_SKILLS.find((s) => s.slug === slug)!;
      expect(entry.hasFullSource).toBe(true);
      expect(entry.instructions.length).toBeLessThan(1000);
      const fullText = await loadSkillFullInstructions(entry);
      expect(fullText.length).toBeGreaterThan(1500);
      expect(fullText.length).toBeGreaterThan(entry.instructions.length * 3);
    }

    const humanizerEntry = BUILTIN_SKILLS.find((s) => s.slug === 'humanizer')!;
    const fullHumanizer = await loadSkillFullInstructions(humanizerEntry);
    expect(fullHumanizer).toContain('# Humanizer: remove AI writing patterns');
    expect(fullHumanizer).toContain('Not X but Y');

    const antiDefZh = await loadSkillFullInstructions(
      BUILTIN_SKILLS.find((s) => s.slug === 'anti-defensive-writing')!,
    );
    expect(antiDefZh).toContain('The Press-Release Principle');

    const antiDefEn = await loadSkillFullInstructions(
      BUILTIN_SKILLS.find((s) => s.slug === 'anti-defensive-writing-en')!,
    );
    expect(antiDefEn).toContain('Paper as Press Conference');

    const skills = BUILTIN_SKILLS.map((s) =>
      s.slug === 'humanizer' || s.slug === 'peer-review-rebuttal-pro'
        ? { ...s, enabled: true }
        : s,
    );

    // Summary task injects zero writing/rebuttal skills
    const summaryComposed = await composeSystemPromptWithSkillsAsync('Summarize diff.', skills, 'summary');
    expect(summaryComposed.appliedSkills).toEqual([]);
    expect(summaryComposed.systemPrompt).toBe('Summarize diff.');

    // Rewrite task lazy-loads full humanizer, skips rebuttal skill
    const rewriteComposed = await composeSystemPromptWithSkillsAsync('Rewrite prose.', skills, 'rewrite');
    expect(rewriteComposed.appliedSkills.map((s) => s.slug)).toEqual(['humanizer']);
    expect(rewriteComposed.systemPrompt).toContain('# Humanizer: remove AI writing patterns');
    expect(rewriteComposed.systemPrompt).not.toContain('peer-review-rebuttal-pro');
  });

  it('keeps not-but-killer-cn and not-but-killer-en independent with full reference banks & offline cleanup', async () => {
    const cnEntry = BUILTIN_SKILLS.find((s) => s.slug === 'not-but-killer-cn')!;
    const enEntry = BUILTIN_SKILLS.find((s) => s.slug === 'not-but-killer-en')!;
    expect(cnEntry.id).not.toBe(enEntry.id);
    expect(cnEntry.language).toBe('zh');
    expect(enEntry.language).toBe('en');

    const fullCn = await loadSkillFullInstructions(cnEntry);
    expect(fullCn).toContain('# not-but-killer-cn');
    expect(fullCn).toContain('五类禁用句型');
    expect(fullCn).toContain('七大典型学科场景改写示例');

    const fullEn = await loadSkillFullInstructions(enEntry);
    expect(fullEn).toContain('# not-but-killer-en');
    expect(fullEn).toContain('Five Prohibited Pattern Families');
    expect(fullEn).toContain('Disciplinary Before/After Rewrite Bank');

    // Enabling only CN injects only not-but-killer-cn
    const onlyCnSkills = resolveMergedSkills([
      { ...cnEntry, enabled: true },
    ]);
    const cnComposed = await composeSystemPromptWithSkillsAsync('Rewrite prose.', onlyCnSkills, 'rewrite');
    expect(cnComposed.appliedSkills.map((s) => s.slug)).toEqual(['not-but-killer-cn']);
    expect(cnComposed.systemPrompt).toContain('# not-but-killer-cn');
    expect(cnComposed.systemPrompt).not.toContain('# not-but-killer-en');

    // Enabling only EN injects only not-but-killer-en
    const onlyEnSkills = resolveMergedSkills([
      { ...enEntry, enabled: true },
    ]);
    const enComposed = await composeSystemPromptWithSkillsAsync('Rewrite prose.', onlyEnSkills, 'rewrite');
    expect(enComposed.appliedSkills.map((s) => s.slug)).toEqual(['not-but-killer-en']);
    expect(enComposed.systemPrompt).toContain('# not-but-killer-en');
    expect(enComposed.systemPrompt).not.toContain('# not-but-killer-cn');

    const draft =
      '性能提升不是因为激进缓存，而是因为无锁队列分区 [@zotero:001]。The gain is not because of caching, but because of batching for $E = mc^2$.';
    const cleaned = applyOfflineSkillsToText(draft, [cnEntry]);
    expect(cleaned).not.toContain('不是因为激进缓存，而是因为');
    expect(cleaned).toContain('源于');
    expect(cleaned).not.toContain('not because of caching, but because of');
    expect(cleaned).toContain('due to');
    expect(cleaned).toContain('[@zotero:001]');
    expect(cleaned).toContain('$E = mc^2$');
  });
});
