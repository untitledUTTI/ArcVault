import type { ArchiveDocument, Branch, Snapshot } from '../types/archive';

export function isDocumentTrashed(doc: Pick<ArchiveDocument, 'trashedAt'>): boolean {
  return Boolean(doc.trashedAt);
}

export function getActiveDocuments(documents: ArchiveDocument[]): ArchiveDocument[] {
  return documents.filter((d) => !isDocumentTrashed(d));
}

export function getTrashedDocuments(documents: ArchiveDocument[]): ArchiveDocument[] {
  return documents
    .filter((d) => isDocumentTrashed(d))
    .slice()
    .sort((a, b) => (b.trashedAt ?? '').localeCompare(a.trashedAt ?? ''));
}

export function canMoveDocumentToTrash(
  doc: Pick<ArchiveDocument, 'spaceId' | 'isSealed'>,
  vaultUnlocked: boolean,
): { allowed: boolean; reason?: 'sealed' | 'vault-locked' } {
  if (doc.spaceId === 'sp_vault' && !vaultUnlocked) {
    return { allowed: false, reason: 'vault-locked' };
  }
  if (doc.isSealed) {
    return { allowed: false, reason: 'sealed' };
  }
  return { allowed: true };
}

export function moveDocumentToTrash(
  documents: ArchiveDocument[],
  docId: string,
  nowIso?: string,
): {
  documents: ArchiveDocument[];
  trashedDoc: ArchiveDocument | null;
  nextActiveDocId: string | null;
} {
  const target = documents.find((d) => d.id === docId);
  if (!target) {
    return { documents, trashedDoc: null, nextActiveDocId: null };
  }
  if (isDocumentTrashed(target)) {
    const active = getActiveDocuments(documents);
    const sameSpace = active.find((d) => d.spaceId === (target.trashedFromSpaceId ?? target.spaceId));
    return {
      documents,
      trashedDoc: target,
      nextActiveDocId: sameSpace?.id ?? active[0]?.id ?? null,
    };
  }

  const trashedAt = nowIso ?? new Date().toISOString();
  const updatedTarget: ArchiveDocument = {
    ...target,
    trashedAt,
    trashedFromSpaceId: target.spaceId,
  };
  const nextDocs = documents.map((d) => (d.id === docId ? updatedTarget : d));
  const remainingActive = getActiveDocuments(nextDocs);
  const sameSpaceDoc = remainingActive.find((d) => d.spaceId === target.spaceId);

  return {
    documents: nextDocs,
    trashedDoc: updatedTarget,
    nextActiveDocId: sameSpaceDoc?.id ?? remainingActive[0]?.id ?? null,
  };
}

export function restoreDocumentFromTrash(
  documents: ArchiveDocument[],
  docId: string,
): {
  documents: ArchiveDocument[];
  restoredDoc: ArchiveDocument | null;
} {
  const target = documents.find((d) => d.id === docId);
  if (!target || !isDocumentTrashed(target)) {
    return { documents, restoredDoc: null };
  }

  const restoredDoc: ArchiveDocument = {
    ...target,
    spaceId: target.trashedFromSpaceId ?? target.spaceId,
    trashedAt: undefined,
    trashedFromSpaceId: undefined,
  };

  return {
    documents: documents.map((d) => (d.id === docId ? restoredDoc : d)),
    restoredDoc,
  };
}

export function permanentlyDeleteFromTrash(
  documents: ArchiveDocument[],
  docId: string,
  branches?: Branch[],
  snapshots?: Snapshot[],
): {
  documents: ArchiveDocument[];
  deletedDoc: ArchiveDocument | null;
  branches?: Branch[];
  snapshots?: Snapshot[];
} {
  const target = documents.find((d) => d.id === docId);
  if (!target || !isDocumentTrashed(target)) {
    return { documents, deletedDoc: null, branches, snapshots };
  }

  return {
    documents: documents.filter((d) => d.id !== docId),
    deletedDoc: target,
    branches: branches?.filter((b) => b.documentId !== docId),
    snapshots: snapshots?.filter((s) => s.documentId !== docId),
  };
}

export function emptyTrash(
  documents: ArchiveDocument[],
  branches?: Branch[],
  snapshots?: Snapshot[],
): {
  documents: ArchiveDocument[];
  deletedCount: number;
  deletedIds: string[];
  branches?: Branch[];
  snapshots?: Snapshot[];
} {
  const trashedIds = new Set(
    documents.filter((d) => isDocumentTrashed(d)).map((d) => d.id),
  );
  if (trashedIds.size === 0) {
    return {
      documents,
      deletedCount: 0,
      deletedIds: [],
      branches,
      snapshots,
    };
  }

  return {
    documents: documents.filter((d) => !trashedIds.has(d.id)),
    deletedCount: trashedIds.size,
    deletedIds: Array.from(trashedIds),
    branches: branches?.filter((b) => !trashedIds.has(b.documentId)),
    snapshots: snapshots?.filter((s) => !trashedIds.has(s.documentId)),
  };
}
