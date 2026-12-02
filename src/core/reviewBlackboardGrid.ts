import type { AnnotationItem } from '../types/archive';

export const BLACKBOARD_NOTES_PER_ROW = 6;

export interface BlackboardLevel1Section {
  id: string;
  title: string;
  start: number;
  end: number;
  isHeading: true;
}

export interface BlackboardGridPartition {
  id: string;
  title: string;
  start: number;
  end: number;
  isHeading: boolean;
  commentNotes: AnnotationItem[];
  revisionNotes: AnnotationItem[];
  openCount: number;
}

export interface BlackboardGridDimensions {
  cols: number;
  rows: number;
}

/**
 * Extracts only Level-1 Markdown headings (`# Heading`) from `documentText`.
 * Subheadings (`##`, `###`, etc.) are intentionally excluded.
 */
export function extractLevel1Sections(documentText: string): BlackboardLevel1Section[] {
  const raw: Array<{ title: string; start: number }> = [];
  const lines = documentText.split('\n');
  let offset = 0;
  for (const line of lines) {
    const trimmed = line.trim();
    if (/^#\s+/.test(trimmed)) {
      const title = trimmed.replace(/^#\s+/, '').trim();
      if (title) {
        raw.push({ title, start: offset });
      }
    }
    offset += line.length + 1;
  }

  const endSentinel = Math.max(documentText.length + 1, offset + 1);
  return raw.map((item, idx) => ({
    id: `h1-${idx}-${item.start}`,
    title: item.title,
    start: item.start,
    end: idx + 1 < raw.length ? raw[idx + 1].start : endSentinel,
    isHeading: true,
  }));
}

/**
 * Partitions filtered annotation/revision notes into chapter grid cells keyed by
 * Level-1 headings, keeping comments and revisions in independent lists.
 */
export function buildBlackboardGridPartitions({
  documentText,
  notes,
  isZh,
}: {
  documentText: string;
  notes: AnnotationItem[];
  isZh: boolean;
}): BlackboardGridPartition[] {
  const h1Sections = extractLevel1Sections(documentText);
  const endSentinel = documentText.length + 1;

  const makePartition = (
    id: string,
    title: string,
    start: number,
    end: number,
    isHeading: boolean,
  ): BlackboardGridPartition => ({
    id,
    title,
    start,
    end,
    isHeading,
    commentNotes: [],
    revisionNotes: [],
    openCount: 0,
  });

  const cells: BlackboardGridPartition[] = [];
  if (h1Sections.length === 0) {
    cells.push(
      makePartition('__all__', isZh ? '全文' : 'Full Document', 0, endSentinel, false),
    );
  } else {
    const hasPrefaceNote = notes.some((ann) => ann.anchorStart < h1Sections[0].start);
    if (hasPrefaceNote) {
      cells.push(
        makePartition(
          '__preface__',
          isZh ? '前言' : 'Preface',
          0,
          h1Sections[0].start,
          false,
        ),
      );
    }
    for (const sec of h1Sections) {
      cells.push(makePartition(sec.id, sec.title, sec.start, sec.end, true));
    }
  }

  for (const ann of notes) {
    let target = cells[cells.length - 1];
    if (ann.anchorStart < cells[0].start) {
      target = cells[0];
    } else {
      for (const cell of cells) {
        if (ann.anchorStart >= cell.start && ann.anchorStart < cell.end) {
          target = cell;
          break;
        }
      }
    }
    if (ann.type === 'comment') {
      target.commentNotes.push(ann);
    } else {
      target.revisionNotes.push(ann);
    }
    if (ann.status === 'open') {
      target.openCount += 1;
    }
  }

  return cells;
}

/**
 * Computes horizontal grid dimensions (`cols >= rows`) for `count` partitions.
 * For example, 6 partitions produce a 3x2 horizontal grid.
 */
export function computeBlackboardGridDimensions(count: number): BlackboardGridDimensions {
  if (count <= 1) return { cols: 1, rows: 1 };
  if (count <= 3) return { cols: count, rows: 1 };
  const cols = Math.ceil(Math.sqrt(count));
  const rows = Math.ceil(count / cols);
  return { cols, rows };
}

/**
 * Splits a note list into rows of at most `maxPerRow` (default 6) notes.
 */
export function chunkBlackboardNotes<T>(
  items: readonly T[],
  maxPerRow: number = BLACKBOARD_NOTES_PER_ROW,
): T[][] {
  if (items.length === 0 || maxPerRow <= 0) return [];
  const rows: T[][] = [];
  for (let i = 0; i < items.length; i += maxPerRow) {
    rows.push(items.slice(i, i + maxPerRow));
  }
  return rows;
}
