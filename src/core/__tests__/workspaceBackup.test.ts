import { describe, expect, it } from 'vitest';
import {
  WORKSPACE_BACKUP_VERSION,
  parseWorkspaceState,
  serializeWorkspaceState,
} from '../workspaceBackup';
import { BUILTIN_TABLE_STYLE_PRESETS, DEFAULT_LONG_QUOTE_CONFIG } from '../ooxml/tableQuoteEngine';
import type { ArchiveDocument, ExportTemplate } from '../../types/archive';

function createSampleDoc(): ArchiveDocument {
  return {
    id: 'doc-1',
    spaceId: 'space-paper',
    title: 'Crash Recovery Test',
    sourceExt: '.md',
    sourceFileName: 'crash-recovery.md',
    backupFormat: 'both',
    activeFormat: 'markdown',
    markdownText: '# Title\n\nBody text.',
    latexText: '\\section{Title}\n\nBody text.',
    annotations: [],
    coverXmlNodes: [],
    coverRule: {
      documentId: 'doc-1',
      coverEndBlockIndex: 0,
      remember: false,
      coverBlockCount: 0,
    },
    citationsSidecar: [],
    mediaAssets: {},
    currentBranchId: 'branch-main',
    isSealed: false,
    createdAt: '2026-11-26T12:00:00.000Z',
    updatedAt: '2026-11-26T12:00:00.000Z',
    tags: [],
  };
}

describe('Workspace auto-save & scheduled backup serialization', () => {
  it('round-trips workspace state with documents, snapshots, and CAS objects', () => {
    const raw = serializeWorkspaceState({
      activeSpaceId: 'space-paper',
      activeDocId: 'doc-1',
      documents: [createSampleDoc()],
      branches: [],
      snapshots: [],
      darlings: [],
      motivations: [],
      linkedAssets: [],
      writingActivity: [],
      casObjects: { hash123: '# Title\n\nBody text.' },
      savedAt: '2026-11-26T12:00:00.000Z',
    });

    const parsed = parseWorkspaceState(raw);
    expect(parsed).not.toBeNull();
    expect(parsed?.version).toBe(WORKSPACE_BACKUP_VERSION);
    expect(parsed?.documents).toHaveLength(1);
    expect(parsed?.documents[0].title).toBe('Crash Recovery Test');
    expect(parsed?.casObjects.hash123).toBe('# Title\n\nBody text.');
    expect(parsed?.exportTemplates).toEqual([]);
  });

  it('remains backward-compatible with v1 backups missing exportTemplates', () => {
    const v1Raw = JSON.stringify({
      version: 1,
      savedAt: '2026-11-26T12:00:00.000Z',
      activeSpaceId: 'space-paper',
      activeDocId: 'doc-1',
      documents: [createSampleDoc()],
      casObjects: {},
    });
    const parsed = parseWorkspaceState(v1Raw);
    expect(parsed).not.toBeNull();
    expect(parsed?.version).toBe(1);
    expect(parsed?.exportTemplates).toEqual([]);
  });

  it('returns null for malformed or empty payloads', () => {
    expect(parseWorkspaceState(null)).toBeNull();
    expect(parseWorkspaceState('')).toBeNull();
    expect(parseWorkspaceState('not-json')).toBeNull();
    expect(parseWorkspaceState(JSON.stringify({ version: 1 }))).toBeNull();
  });

  it('round-trips Phase 3 tableStylePresets, longQuoteConfig, and document overrides', () => {
    const doc: ArchiveDocument = {
      ...createSampleDoc(),
      tablePresetOverrides: { 'tbl-0': 'builtin_table_three_line' },
      longQuoteOverrides: { lq_1234abcd_0: 'include' },
    };
    const tpl: ExportTemplate = {
      id: 'tpl_word_1',
      name: 'School Word',
      kind: 'word',
      createdAt: '2026-01-01T00:00:00.000Z',
      updatedAt: '2026-01-01T00:00:00.000Z',
      word: {
        coverXmlNodes: [],
        coverEndBlockIndex: 0,
        roleStyles: {},
        defaultTablePresetId: 'builtin_table_three_line',
        coreProperties: {},
      },
    };
    const customPreset = {
      ...BUILTIN_TABLE_STYLE_PRESETS[0],
      id: 'custom_tbl_1',
      name: 'My Three Line',
      isBuiltin: false,
      source: 'custom' as const,
    };
    const raw = serializeWorkspaceState({
      activeSpaceId: 'space-paper',
      activeDocId: 'doc-1',
      documents: [doc],
      branches: [],
      snapshots: [],
      darlings: [],
      motivations: [],
      linkedAssets: [],
      writingActivity: [],
      casObjects: {},
      exportTemplates: [tpl],
      tableStylePresets: [customPreset],
      longQuoteConfig: {
        ...DEFAULT_LONG_QUOTE_CONFIG,
        heuristicMinChars: 55,
      },
    });
    const parsed = parseWorkspaceState(raw);
    expect(parsed?.tableStylePresets).toHaveLength(1);
    expect(parsed?.tableStylePresets?.[0].id).toBe('custom_tbl_1');
    expect(parsed?.longQuoteConfig?.heuristicMinChars).toBe(55);
    expect(parsed?.documents[0].tablePresetOverrides).toEqual({
      'tbl-0': 'builtin_table_three_line',
    });
    expect(parsed?.documents[0].longQuoteOverrides).toEqual({
      lq_1234abcd_0: 'include',
    });
    expect(parsed?.exportTemplates?.[0].word?.defaultTablePresetId).toBe(
      'builtin_table_three_line',
    );
  });
});
