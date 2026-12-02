import { describe, expect, it } from 'vitest';
import {
  buildBlackboardGridPartitions,
  chunkBlackboardNotes,
  computeBlackboardGridDimensions,
  extractLevel1Sections,
} from '../reviewBlackboardGrid';
import type { AnnotationItem } from '../../types/archive';

function makeAnn(
  id: string,
  type: 'comment' | 'revision',
  anchorStart: number,
  status: 'open' | 'resolved' | 'accepted' | 'rejected' = 'open',
): AnnotationItem {
  return {
    id,
    type,
    author: 'Reviewer',
    date: '2026-12-02',
    originalText: `quote-${id}`,
    commentText: type === 'comment' ? `comment-${id}` : undefined,
    suggestedText: type === 'revision' ? `suggest-${id}` : undefined,
    anchorStart,
    anchorEnd: anchorStart + 4,
    status,
    replies: [],
  };
}

describe('reviewBlackboardGrid', () => {
  it('extracts only Level-1 headings and excludes ## / ### subheadings', () => {
    const doc = [
      '# 第一章 引言',
      '正文内容',
      '## 1.1 背景',
      '### 1.1.1 细节',
      '# 第二章 方法',
      '## 2.1 模型',
      '# 第三章 实验',
    ].join('\n');

    const sections = extractLevel1Sections(doc);
    expect(sections.map((s) => s.title)).toEqual([
      '第一章 引言',
      '第二章 方法',
      '第三章 实验',
    ]);
  });

  it('partitions 6 Level-1 headings into a 3x2 horizontal grid with independent comments and revisions', () => {
    const doc = [
      '# 一、引言',
      '引言内容',
      '# 二、相关工作',
      '工作内容',
      '## 2.1 子节',
      '# 三、系统设计',
      '设计内容',
      '# 四、实验评估',
      '实验内容',
      '# 五、讨论',
      '讨论内容',
      '# 六、结论',
      '结论内容',
    ].join('\n');

    const sections = extractLevel1Sections(doc);
    expect(sections).toHaveLength(6);

    const dims = computeBlackboardGridDimensions(sections.length);
    expect(dims).toEqual({ cols: 3, rows: 2 });

    const notes: AnnotationItem[] = [
      makeAnn('c1', 'comment', sections[0].start + 2),
      makeAnn('r1', 'revision', sections[0].start + 5),
      makeAnn('c2', 'comment', sections[2].start + 2),
      makeAnn('c3', 'comment', sections[5].start + 2, 'resolved'),
    ];

    const partitions = buildBlackboardGridPartitions({
      documentText: doc,
      notes,
      isZh: true,
    });

    expect(partitions).toHaveLength(6);
    expect(partitions[0].commentNotes.map((n) => n.id)).toEqual(['c1']);
    expect(partitions[0].revisionNotes.map((n) => n.id)).toEqual(['r1']);
    expect(partitions[2].commentNotes.map((n) => n.id)).toEqual(['c2']);
    expect(partitions[2].revisionNotes).toEqual([]);
    expect(partitions[5].commentNotes.map((n) => n.id)).toEqual(['c3']);
    expect(partitions[5].openCount).toBe(0);
  });

  it('creates a preface partition only when notes precede the first Level-1 heading, and a fallback partition when none exist', () => {
    const docWithH1 = '摘要文本\n# 第一章\n章节文本';
    const withPreface = buildBlackboardGridPartitions({
      documentText: docWithH1,
      notes: [makeAnn('c0', 'comment', 1), makeAnn('c1', 'comment', 10)],
      isZh: true,
    });
    expect(withPreface.map((p) => p.title)).toEqual(['前言', '第一章']);
    expect(withPreface[0].isHeading).toBe(false);
    expect(withPreface[0].commentNotes.map((n) => n.id)).toEqual(['c0']);
    expect(withPreface[1].commentNotes.map((n) => n.id)).toEqual(['c1']);

    const noH1Doc = '## 仅二级标题\n一段正文';
    const fallback = buildBlackboardGridPartitions({
      documentText: noH1Doc,
      notes: [makeAnn('c2', 'comment', 4)],
      isZh: false,
    });
    expect(fallback).toHaveLength(1);
    expect(fallback[0].title).toBe('Full Document');
    expect(fallback[0].isHeading).toBe(false);
    expect(fallback[0].commentNotes.map((n) => n.id)).toEqual(['c2']);
  });

  it('chunks notes into rows of at most 6 items while preserving order', () => {
    const items = Array.from({ length: 13 }, (_, i) => makeAnn(`n${i}`, 'comment', i));
    const rows = chunkBlackboardNotes(items);
    expect(rows.map((r) => r.length)).toEqual([6, 6, 1]);
    expect(rows[0].map((n) => n.id)).toEqual(['n0', 'n1', 'n2', 'n3', 'n4', 'n5']);
    expect(rows[2].map((n) => n.id)).toEqual(['n12']);
    expect(chunkBlackboardNotes([])).toEqual([]);
  });
});
