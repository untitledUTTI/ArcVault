import { describe, expect, it } from 'vitest';
import {
  canMoveDocumentToTrash,
  emptyTrash,
  getActiveDocuments,
  getTrashedDocuments,
  moveDocumentToTrash,
  permanentlyDeleteFromTrash,
  restoreDocumentFromTrash,
} from '../trash';
import type { ArchiveDocument, Branch, Snapshot } from '../../types/archive';

function makeDoc(overrides: Partial<ArchiveDocument>): ArchiveDocument {
  return {
    id: 'doc_1',
    spaceId: 'sp_paper',
    title: '测试论文',
    sourceExt: '.md',
    sourceFileName: 'test.md',
    backupFormat: 'markdown',
    activeFormat: 'markdown',
    markdownText: '# 正文',
    latexText: '\\section{正文}',
    annotations: [],
    coverXmlNodes: [],
    coverRule: {
      documentId: 'doc_1',
      coverEndBlockIndex: 0,
      remember: true,
      coverBlockCount: 0,
    },
    citationsSidecar: [],
    mediaAssets: {},
    isSealed: false,
    updatedAt: '2026-11-26T10:00:00.000Z',
    createdAt: '2026-11-26T09:00:00.000Z',
    currentBranchId: 'br_1',
    tags: [],
    ...overrides,
  };
}

function makeSnap(id: string, documentId: string, branchId: string): Snapshot {
  return {
    id,
    documentId,
    branchId,
    parentId: null,
    createdAt: '2026-12-01T00:00:00.000Z',
    label: 'v1',
    isMilestone: false,
    tags: [],
    contentHash: `c_${id}`,
    markdownHash: `h_${id}`,
    latexHash: `hl_${id}`,
    wordCount: 10,
    deltaChars: 10,
    aiSummary: '',
    annotationsCount: 0,
  };
}

describe('Built-in Permanent Trash', () => {
  it('moves a document to trash, keeps it permanently, and picks next active sibling doc', () => {
    const docs = [
      makeDoc({ id: 'doc_a', spaceId: 'sp_paper', title: '论文 A' }),
      makeDoc({ id: 'doc_b', spaceId: 'sp_paper', title: '论文 B' }),
      makeDoc({ id: 'doc_c', spaceId: 'sp_writing', title: '随笔 C' }),
    ];

    const res = moveDocumentToTrash(docs, 'doc_a', '2026-11-26T16:30:00.000Z');
    expect(res.trashedDoc?.trashedAt).toBe('2026-11-26T16:30:00.000Z');
    expect(res.trashedDoc?.trashedFromSpaceId).toBe('sp_paper');
    expect(res.nextActiveDocId).toBe('doc_b');

    const active = getActiveDocuments(res.documents);
    expect(active.map((d) => d.id)).toEqual(['doc_b', 'doc_c']);

    const trashed = getTrashedDocuments(res.documents);
    expect(trashed.map((d) => d.id)).toEqual(['doc_a']);
  });

  it('sorts trashed documents newest-first and restores to original space intact', () => {
    const docs = [
      makeDoc({
        id: 'doc_old',
        spaceId: 'sp_office',
        title: '旧汇报',
        trashedAt: '2026-11-20T08:00:00.000Z',
        trashedFromSpaceId: 'sp_office',
      }),
      makeDoc({
        id: 'doc_new',
        spaceId: 'sp_paper',
        title: '新草稿',
        markdownText: '保留完整正文与版本',
        trashedAt: '2026-11-26T12:00:00.000Z',
        trashedFromSpaceId: 'sp_paper',
      }),
    ];

    const trashed = getTrashedDocuments(docs);
    expect(trashed.map((d) => d.id)).toEqual(['doc_new', 'doc_old']);

    const restored = restoreDocumentFromTrash(docs, 'doc_new');
    expect(restored.restoredDoc).not.toBeNull();
    expect(restored.restoredDoc?.spaceId).toBe('sp_paper');
    expect(restored.restoredDoc?.trashedAt).toBeUndefined();
    expect(restored.restoredDoc?.trashedFromSpaceId).toBeUndefined();
    expect(restored.restoredDoc?.markdownText).toBe('保留完整正文与版本');
    expect(getActiveDocuments(restored.documents).map((d) => d.id)).toEqual(['doc_new']);
    expect(getTrashedDocuments(restored.documents).map((d) => d.id)).toEqual(['doc_old']);
  });

  it('blocks moving sealed or locked-vault documents to trash', () => {
    const sealedDoc = makeDoc({ id: 'doc_sealed', spaceId: 'sp_paper', isSealed: true });
    expect(canMoveDocumentToTrash(sealedDoc, true)).toEqual({
      allowed: false,
      reason: 'sealed',
    });

    const vaultDoc = makeDoc({ id: 'doc_vault', spaceId: 'sp_vault', isSealed: false });
    expect(canMoveDocumentToTrash(vaultDoc, false)).toEqual({
      allowed: false,
      reason: 'vault-locked',
    });
    expect(canMoveDocumentToTrash(vaultDoc, true)).toEqual({ allowed: true });
  });

  it('permanently deletes a single trashed document and its branches/snapshots without affecting active docs', () => {
    const docs = [
      makeDoc({ id: 'doc_active', title: '保留文档' }),
      makeDoc({ id: 'doc_t1', title: '待删1', trashedAt: '2026-12-01T10:00:00.000Z' }),
      makeDoc({ id: 'doc_t2', title: '待删2', trashedAt: '2026-12-01T11:00:00.000Z' }),
    ];
    const branches: Branch[] = [
      { id: 'b_a', documentId: 'doc_active', name: '主线', isMain: true, createdAt: '2026-12-01T00:00:00.000Z', headSnapshotId: 's_a' },
      { id: 'b_1', documentId: 'doc_t1', name: '主线', isMain: true, createdAt: '2026-12-01T00:00:00.000Z', headSnapshotId: 's_1' },
      { id: 'b_2', documentId: 'doc_t2', name: '主线', isMain: true, createdAt: '2026-12-01T00:00:00.000Z', headSnapshotId: 's_2' },
    ];
    const snapshots: Snapshot[] = [
      makeSnap('s_a', 'doc_active', 'b_a'),
      makeSnap('s_1', 'doc_t1', 'b_1'),
      makeSnap('s_2', 'doc_t2', 'b_2'),
    ];

    // Guard: active doc cannot be permanently deleted
    const refused = permanentlyDeleteFromTrash(docs, 'doc_active', branches, snapshots);
    expect(refused.deletedDoc).toBeNull();
    expect(refused.documents).toHaveLength(3);

    const deletedOne = permanentlyDeleteFromTrash(docs, 'doc_t1', branches, snapshots);
    expect(deletedOne.deletedDoc?.id).toBe('doc_t1');
    expect(deletedOne.documents.map((d) => d.id)).toEqual(['doc_active', 'doc_t2']);
    expect(deletedOne.branches?.map((b) => b.id)).toEqual(['b_a', 'b_2']);
    expect(deletedOne.snapshots?.map((s) => s.id)).toEqual(['s_a', 's_2']);
  });

  it('empties all trashed documents and their branches/snapshots while preserving active documents', () => {
    const docs = [
      makeDoc({ id: 'doc_active', title: '保留文档' }),
      makeDoc({ id: 'doc_t1', title: '待删1', trashedAt: '2026-12-01T10:00:00.000Z' }),
      makeDoc({ id: 'doc_t2', title: '待删2', trashedAt: '2026-12-01T11:00:00.000Z' }),
    ];
    const branches: Branch[] = [
      { id: 'b_a', documentId: 'doc_active', name: '主线', isMain: true, createdAt: '2026-12-01T00:00:00.000Z', headSnapshotId: 's_a' },
      { id: 'b_1', documentId: 'doc_t1', name: '主线', isMain: true, createdAt: '2026-12-01T00:00:00.000Z', headSnapshotId: 's_1' },
      { id: 'b_2', documentId: 'doc_t2', name: '主线', isMain: true, createdAt: '2026-12-01T00:00:00.000Z', headSnapshotId: null },
    ];
    const snapshots: Snapshot[] = [
      makeSnap('s_a', 'doc_active', 'b_a'),
      makeSnap('s_1', 'doc_t1', 'b_1'),
    ];

    const emptied = emptyTrash(docs, branches, snapshots);
    expect(emptied.deletedCount).toBe(2);
    expect(emptied.deletedIds).toEqual(['doc_t1', 'doc_t2']);
    expect(emptied.documents.map((d) => d.id)).toEqual(['doc_active']);
    expect(emptied.branches?.map((b) => b.id)).toEqual(['b_a']);
    expect(emptied.snapshots?.map((s) => s.id)).toEqual(['s_a']);

    const alreadyEmpty = emptyTrash(emptied.documents, emptied.branches, emptied.snapshots);
    expect(alreadyEmpty.deletedCount).toBe(0);
    expect(alreadyEmpty.deletedIds).toEqual([]);
  });
});
