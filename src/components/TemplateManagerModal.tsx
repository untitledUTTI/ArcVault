import React, { useRef, useState } from 'react';
import {
  AlertCircle,
  Copy,
  Download,
  FileCode2,
  FileSpreadsheet,
  FileText,
  FolderArchive,
  Layers,
  Plus,
  Quote,
  Sparkles,
  Trash2,
  Upload,
  X,
} from 'lucide-react';
import type { ExportTemplate } from '../types/archive';
import {
  BUILTIN_LATEX_TEMPLATES,
  inspectLatexZipTemplate,
  type LatexZipInspectionResult,
} from '../core/ooxml/templateEngine';

interface TemplateManagerModalProps {
  isZh?: boolean;
  templates: ExportTemplate[];
  activeDocHasBaseDocx: boolean;
  activeDocTitle?: string;
  onImportWordTemplateFile: (fileName: string, bytes: Uint8Array) => Promise<void>;
  onCreateWordTemplateFromActiveDoc: () => Promise<void>;
  onReinspectWordTemplate?: (tpl: ExportTemplate) => Promise<void>;
  onSaveLatexTemplate: (params: {
    id?: string;
    name: string;
    description?: string;
    preambleTex: string;
    placeholderToken: string;
    zipInspection?: LatexZipInspectionResult;
    entryTexPath?: string;
    existingBundleZipCasHash?: string;
    existingClsFiles?: string[];
    existingSourceFileName?: string;
    existingMode?: 'single-tex' | 'zip-bundle';
  }) => Promise<void>;
  onDeleteTemplate: (id: string) => void;
  onDuplicateTemplate: (tpl: ExportTemplate) => void;
  onExportTemplateBackup?: (tpl: ExportTemplate) => void;
  onImportTemplateBackup?: (rawJson: string) => Promise<number>;
  tablePresetCount?: number;
  onOpenTablePresetManager?: () => void;
  onOpenLongQuoteConfig?: () => void;
  onClose: () => void;
}

export const TemplateManagerModal: React.FC<TemplateManagerModalProps> = ({
  isZh = true,
  templates,
  activeDocHasBaseDocx,
  activeDocTitle,
  onImportWordTemplateFile,
  onCreateWordTemplateFromActiveDoc,
  onReinspectWordTemplate,
  onSaveLatexTemplate,
  onDeleteTemplate,
  onDuplicateTemplate,
  onExportTemplateBackup,
  onImportTemplateBackup,
  tablePresetCount = 0,
  onOpenTablePresetManager,
  onOpenLongQuoteConfig,
  onClose,
}) => {
  const wordInputRef = useRef<HTMLInputElement>(null);
  const latexInputRef = useRef<HTMLInputElement>(null);
  const backupInputRef = useRef<HTMLInputElement>(null);

  const [filterKind, setFilterKind] = useState<'all' | 'word' | 'latex'>('all');
  const [docNotice, setDocNotice] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  // LaTeX editor state
  const [editingLatex, setEditingLatex] = useState<{
    id?: string;
    mode: 'single-tex' | 'zip-bundle';
    name: string;
    description: string;
    preambleTex: string;
    placeholderToken: string;
    entryTexPath?: string;
    zipInspection?: LatexZipInspectionResult;
    existingBundleZipCasHash?: string;
    existingClsFiles?: string[];
    existingSourceFileName?: string;
  } | null>(null);

  const allTemplates = [...templates, ...BUILTIN_LATEX_TEMPLATES.filter((b) => !templates.some((t) => t.id === b.id))];
  const visibleTemplates = allTemplates.filter((t) => filterKind === 'all' || t.kind === filterKind);

  const handleWordFilePicked = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    setDocNotice(null);
    setBusy(true);
    try {
      const bytes = new Uint8Array(await file.arrayBuffer());
      await onImportWordTemplateFile(file.name, bytes);
    } catch (err) {
      setDocNotice(err instanceof Error ? err.message : String(err));
    } finally {
      setBusy(false);
    }
  };

  const handleLatexFilePicked = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    setDocNotice(null);
    setBusy(true);
    try {
      const lower = file.name.toLowerCase();
      if (lower.endsWith('.zip')) {
        const bytes = new Uint8Array(await file.arrayBuffer());
        const inspection = await inspectLatexZipTemplate(bytes, file.name);
        setEditingLatex({
          mode: 'zip-bundle',
          name: file.name.replace(/\.zip$/i, ''),
          description: `LaTeX 整包模板 (${inspection.clsFiles.join(', ') || 'TeX bundle'})`,
          preambleTex: inspection.entryTexContent,
          placeholderToken: '{{BODY}}',
          entryTexPath: inspection.entryTexPath,
          zipInspection: inspection,
          existingClsFiles: inspection.clsFiles,
          existingSourceFileName: file.name,
        });
      } else {
        const text = await file.text();
        setEditingLatex({
          mode: 'single-tex',
          name: file.name.replace(/\.tex$/i, ''),
          description: isZh ? '导入自单文件 .tex 导言区' : 'Imported from .tex file',
          preambleTex: text,
          placeholderToken: '{{BODY}}',
          existingSourceFileName: file.name,
        });
      }
    } catch (err) {
      setDocNotice(err instanceof Error ? err.message : String(err));
    } finally {
      setBusy(false);
    }
  };

  const handleBackupFilePicked = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file || !onImportTemplateBackup) return;
    setDocNotice(null);
    setBusy(true);
    try {
      const rawJson = await file.text();
      await onImportTemplateBackup(rawJson);
    } catch (err) {
      setDocNotice(err instanceof Error ? err.message : String(err));
    } finally {
      setBusy(false);
    }
  };

  const openNewSingleLatex = () => {
    setEditingLatex({
      mode: 'single-tex',
      name: isZh ? '自定义 LaTeX 论文模板' : 'Custom LaTeX Template',
      description: '',
      preambleTex: `\\documentclass[12pt,a4paper]{ctexart}
\\usepackage{amsmath,amssymb,booktabs,graphicx}
\\title{{{TITLE}}}
\\author{{{AUTHOR}}}
\\date{{{DATE}}}
\\begin{document}
\\maketitle

{{BODY}}

\\end{document}
`,
      placeholderToken: '{{BODY}}',
    });
  };

  const openEditLatex = (tpl: ExportTemplate) => {
    if (!tpl.latex) return;
    setEditingLatex({
      id: tpl.isBuiltin ? undefined : tpl.id,
      mode: tpl.latex.mode,
      name: tpl.isBuiltin ? `${tpl.name} (副本)` : tpl.name,
      description: tpl.description ?? '',
      preambleTex: tpl.latex.preambleTex,
      placeholderToken: tpl.latex.placeholderToken ?? '{{BODY}}',
      entryTexPath: tpl.latex.entryTexPath,
      existingBundleZipCasHash: tpl.latex.bundleZipCasHash,
      existingClsFiles: tpl.latex.clsFiles,
      existingSourceFileName: tpl.latex.sourceFileName,
    });
  };

  const handleSaveLatexForm = async () => {
    if (!editingLatex) return;
    setBusy(true);
    try {
      await onSaveLatexTemplate({
        id: editingLatex.id,
        name: editingLatex.name.trim() || 'LaTeX Template',
        description: editingLatex.description.trim() || undefined,
        preambleTex: editingLatex.preambleTex,
        placeholderToken: editingLatex.placeholderToken.trim() || '{{BODY}}',
        zipInspection: editingLatex.zipInspection,
        entryTexPath: editingLatex.entryTexPath,
        existingBundleZipCasHash: editingLatex.existingBundleZipCasHash,
        existingClsFiles: editingLatex.existingClsFiles,
        existingSourceFileName: editingLatex.existingSourceFileName,
        existingMode: editingLatex.mode,
      });
      setEditingLatex(null);
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="arc-modal-backdrop" onClick={onClose}>
      <div
        className="arc-modal"
        style={{ maxWidth: 760, width: 'min(94vw, 760px)' }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="arc-modal-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <Layers size={18} color="var(--accent)" />
            <strong>{isZh ? '导出模板库（Word .docx & LaTeX）' : 'Export Templates (Word & LaTeX)'}</strong>
          </div>
          <button type="button" className="arc-btn" onClick={onClose}>
            <X size={14} />
          </button>
        </div>

        <div className="arc-modal-body" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
          <input
            ref={wordInputRef}
            type="file"
            accept=".docx,.doc"
            style={{ display: 'none' }}
            onChange={handleWordFilePicked}
          />
          <input
            ref={latexInputRef}
            type="file"
            accept=".tex,.zip"
            style={{ display: 'none' }}
            onChange={handleLatexFilePicked}
          />
          <input
            ref={backupInputRef}
            type="file"
            accept=".json,application/json"
            style={{ display: 'none' }}
            onChange={handleBackupFilePicked}
          />

          {/* Action Toolbar */}
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
            <button
              type="button"
              className="arc-btn arc-btn-primary"
              disabled={busy}
              onClick={() => wordInputRef.current?.click()}
            >
              <Upload size={14} />
              <span>{isZh ? '导入 Word 模板 (.docx / .doc)' : 'Import Word (.docx/.doc)'}</span>
            </button>
            {activeDocHasBaseDocx && (
              <button
                type="button"
                className="arc-btn"
                disabled={busy}
                onClick={() => void onCreateWordTemplateFromActiveDoc()}
              >
                <Sparkles size={14} />
                <span>
                  {isZh
                    ? `从当前文档提取模板 (${activeDocTitle ?? ''})`
                    : 'Create from Current .docx'}
                </span>
              </button>
            )}
            <button
              type="button"
              className="arc-btn"
              disabled={busy}
              onClick={() => latexInputRef.current?.click()}
            >
              <FolderArchive size={14} />
              <span>{isZh ? '导入 LaTeX (.tex / .zip整包)' : 'Import LaTeX (.tex/.zip)'}</span>
            </button>
            <button type="button" className="arc-btn" disabled={busy} onClick={openNewSingleLatex}>
              <Plus size={14} />
              <span>{isZh ? '新建 LaTeX 导言区模板' : 'New LaTeX Template'}</span>
            </button>
            {onImportTemplateBackup && (
              <button
                type="button"
                className="arc-btn"
                disabled={busy}
                onClick={() => backupInputRef.current?.click()}
              >
                <Upload size={14} />
                <span>{isZh ? '导入模板备份 (.json)' : 'Import Backup (.json)'}</span>
              </button>
            )}
            {onOpenTablePresetManager && (
              <button type="button" className="arc-btn" onClick={onOpenTablePresetManager}>
                <FileSpreadsheet size={14} />
                <span>
                  {isZh
                    ? `表格预设库${tablePresetCount > 0 ? ` (${tablePresetCount})` : ''}`
                    : 'Table Presets'}
                </span>
              </button>
            )}
            {onOpenLongQuoteConfig && (
              <button type="button" className="arc-btn" onClick={onOpenLongQuoteConfig}>
                <Quote size={14} />
                <span>{isZh ? '长引用规则与样式' : 'Long Quote Rules'}</span>
              </button>
            )}
          </div>

          {docNotice && (
            <div
              style={{
                display: 'flex',
                alignItems: 'flex-start',
                gap: 8,
                padding: '9px 12px',
                borderRadius: 'var(--arc-radius-sm)',
                background: 'rgba(234, 179, 8, 0.14)',
                border: '1px solid rgba(234, 179, 8, 0.35)',
                fontSize: 12,
                color: 'var(--text-primary)',
              }}
            >
              <AlertCircle size={15} color="#b45309" style={{ flexShrink: 0, marginTop: 2 }} />
              <div style={{ flex: 1, lineHeight: 1.5 }}>{docNotice}</div>
              <button
                type="button"
                className="arc-btn"
                style={{ height: 22, padding: '0 6px' }}
                onClick={() => setDocNotice(null)}
              >
                <X size={12} />
              </button>
            </div>
          )}

          {/* Inline LaTeX Template Editor */}
          {editingLatex && (
            <div
              style={{
                border: '1.5px solid var(--accent)',
                borderRadius: 'var(--arc-radius-sm)',
                padding: 12,
                background: 'var(--bg-subtle)',
                display: 'flex',
                flexDirection: 'column',
                gap: 8,
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                <strong style={{ fontSize: 13 }}>
                  {editingLatex.mode === 'zip-bundle'
                    ? isZh
                      ? '编辑 LaTeX 整包模板 (.zip / .cls)'
                      : 'Edit LaTeX Bundle Template'
                    : isZh
                      ? '编辑 LaTeX 单文件模板 (.tex)'
                      : 'Edit Single-File LaTeX Template'}
                </strong>
                <button
                  type="button"
                  className="arc-btn"
                  style={{ height: 24, fontSize: 11 }}
                  onClick={() => setEditingLatex(null)}
                >
                  {isZh ? '收起' : 'Close'}
                </button>
              </div>
              <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8 }}>
                <input
                  type="text"
                  className="arc-input"
                  value={editingLatex.name}
                  onChange={(e) => setEditingLatex({ ...editingLatex, name: e.target.value })}
                  placeholder={isZh ? '模板名称' : 'Template name'}
                />
                <input
                  type="text"
                  className="arc-input"
                  value={editingLatex.placeholderToken}
                  onChange={(e) =>
                    setEditingLatex({ ...editingLatex, placeholderToken: e.target.value })
                  }
                  placeholder="{{BODY}}"
                />
              </div>
              {editingLatex.mode === 'zip-bundle' && editingLatex.zipInspection && (
                <div style={{ display: 'flex', alignItems: 'center', gap: 8, flexWrap: 'wrap', fontSize: 12 }}>
                  <span>{isZh ? '主入口 .tex：' : 'Entry .tex:'}</span>
                  <select
                    className="arc-input"
                    style={{ width: 'auto', minWidth: 200 }}
                    value={editingLatex.entryTexPath}
                    onChange={(e) => {
                      const nextPath = e.target.value;
                      const nextContent =
                        editingLatex.zipInspection?.texFileContents[nextPath] ??
                        editingLatex.preambleTex;
                      setEditingLatex({
                        ...editingLatex,
                        entryTexPath: nextPath,
                        preambleTex: nextContent,
                      });
                    }}
                  >
                    {editingLatex.zipInspection.texFiles.map((f) => (
                      <option key={f} value={f}>
                        {f}
                      </option>
                    ))}
                  </select>
                  {editingLatex.existingClsFiles && editingLatex.existingClsFiles.length > 0 && (
                    <span className="arc-badge">
                      .cls/.sty: {editingLatex.existingClsFiles.join(', ')}
                    </span>
                  )}
                </div>
              )}
              <textarea
                className="arc-input"
                rows={8}
                style={{ fontFamily: 'monospace', fontSize: 12, lineHeight: 1.5, resize: 'vertical' }}
                value={editingLatex.preambleTex}
                onChange={(e) => setEditingLatex({ ...editingLatex, preambleTex: e.target.value })}
              />
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <span style={{ fontSize: 11, color: 'var(--text-muted)' }}>
                  {isZh
                    ? '支持 {{BODY}}、{{TITLE}}、{{AUTHOR}}、{{DATE}} 占位符；若省略将自动注入到 \\end{document} 前'
                    : 'Supports {{BODY}}, {{TITLE}}, {{AUTHOR}}, {{DATE}} or auto-injects before \\end{document}'}
                </span>
                <button
                  type="button"
                  className="arc-btn arc-btn-primary"
                  disabled={busy}
                  onClick={() => void handleSaveLatexForm()}
                >
                  <span>{isZh ? '保存 LaTeX 模板' : 'Save LaTeX Template'}</span>
                </button>
              </div>
            </div>
          )}

          {/* Filter pills */}
          <div style={{ display: 'flex', gap: 6 }}>
            {(['all', 'word', 'latex'] as const).map((k) => (
              <button
                key={k}
                type="button"
                className={`arc-btn ${filterKind === k ? 'arc-btn-primary' : ''}`}
                style={{ height: 26, fontSize: 11.5 }}
                onClick={() => setFilterKind(k)}
              >
                {k === 'all' ? (isZh ? '全部' : 'All') : k === 'word' ? 'Word (.docx)' : 'LaTeX'}
              </button>
            ))}
          </div>

          {/* Template list */}
          <div style={{ display: 'flex', flexDirection: 'column', gap: 8, maxHeight: 340, overflowY: 'auto' }}>
            {visibleTemplates.map((tpl) => {
              const isWord = tpl.kind === 'word';
              const rolesCount = tpl.word ? Object.keys(tpl.word.roleStyles).length : 0;
              return (
                <div
                  key={tpl.id}
                  style={{
                    padding: '10px 12px',
                    borderRadius: 'var(--arc-radius-sm)',
                    border: '1px solid var(--border-subtle)',
                    background: 'var(--bg-surface)',
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                    gap: 10,
                  }}
                >
                  <div style={{ minWidth: 0, flex: 1 }}>
                    <div style={{ display: 'flex', alignItems: 'center', gap: 6, flexWrap: 'wrap' }}>
                      {isWord ? (
                        <FileText size={15} color="var(--accent)" />
                      ) : (
                        <FileCode2 size={15} color="var(--accent)" />
                      )}
                      <strong style={{ fontSize: 13 }}>{tpl.name}</strong>
                      <span className="arc-badge">
                        {isWord
                          ? 'Word .docx'
                          : tpl.latex?.mode === 'zip-bundle'
                            ? 'LaTeX .zip/.cls'
                            : 'LaTeX .tex'}
                      </span>
                      {tpl.isBuiltin && (
                        <span className="arc-badge" style={{ opacity: 0.75 }}>
                          {isZh ? '内置' : 'Built-in'}
                        </span>
                      )}
                    </div>
                    <div style={{ fontSize: 11.5, color: 'var(--text-muted)', marginTop: 3 }}>
                      {isWord
                        ? isZh
                          ? `已提取 ${rolesCount} 个样式角色 · 封面块 ${tpl.word?.coverEndBlockIndex ?? 0} 个${tpl.word?.baseDocxCasHash ? ' · 已封存 CAS 原包基底' : ''}`
                          : `${rolesCount} role styles · ${tpl.word?.coverEndBlockIndex ?? 0} cover blocks`
                        : tpl.description ||
                          (tpl.latex?.mode === 'zip-bundle'
                            ? `Entry: ${tpl.latex.entryTexPath} (${tpl.latex.clsFiles?.join(', ') || 'zip'})`
                            : 'LaTeX preamble template')}
                    </div>
                  </div>
                  <div style={{ display: 'flex', alignItems: 'center', gap: 6, flexShrink: 0 }}>
                    {isWord && onReinspectWordTemplate && tpl.word?.baseDocxCasHash && (
                      <button
                        type="button"
                        className="arc-btn"
                        style={{ height: 28, fontSize: 11.5 }}
                        onClick={() => void onReinspectWordTemplate(tpl)}
                      >
                        <span>{isZh ? '重选范例/属性' : 'Edit'}</span>
                      </button>
                    )}
                    {!isWord && (
                      <button
                        type="button"
                        className="arc-btn"
                        style={{ height: 28, fontSize: 11.5 }}
                        onClick={() => openEditLatex(tpl)}
                      >
                        <span>{tpl.isBuiltin ? (isZh ? '基于此新建' : 'Clone & Edit') : isZh ? '编辑' : 'Edit'}</span>
                      </button>
                    )}
                    {onExportTemplateBackup && (
                      <button
                        type="button"
                        className="arc-btn"
                        style={{ height: 28, padding: '0 8px' }}
                        title={isZh ? '导出为备份文件 (.json)' : 'Export Backup (.json)'}
                        onClick={() => onExportTemplateBackup(tpl)}
                      >
                        <Download size={13} />
                      </button>
                    )}
                    {!tpl.isBuiltin && (
                      <>
                        <button
                          type="button"
                          className="arc-btn"
                          style={{ height: 28, padding: '0 8px' }}
                          title={isZh ? '复制模板' : 'Duplicate'}
                          onClick={() => onDuplicateTemplate(tpl)}
                        >
                          <Copy size={13} />
                        </button>
                        <button
                          type="button"
                          className="arc-btn"
                          style={{ height: 28, padding: '0 8px', color: '#dc2626' }}
                          title={isZh ? '删除模板' : 'Delete'}
                          onClick={() => onDeleteTemplate(tpl.id)}
                        >
                          <Trash2 size={13} />
                        </button>
                      </>
                    )}
                  </div>
                </div>
              );
            })}
          </div>
        </div>

        <div className="arc-modal-footer">
          <button type="button" className="arc-btn arc-btn-primary" onClick={onClose}>
            {isZh ? '完成' : 'Done'}
          </button>
        </div>
      </div>
    </div>
  );
};
