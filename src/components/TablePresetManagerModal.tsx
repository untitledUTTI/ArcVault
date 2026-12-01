import React, { useMemo, useRef, useState } from 'react';
import {
  AlertCircle,
  Check,
  Copy,
  FileSpreadsheet,
  Plus,
  Sparkles,
  Trash2,
  Upload,
  X,
} from 'lucide-react';
import type {
  TableBorderSpec,
  TableStylePreset,
  WordBorderStyle,
} from '../types/archive';
import {
  createBlankTablePreset,
  extractTablePresetsFromDocx,
  getAllTableStylePresets,
} from '../core/ooxml/tableQuoteEngine';
import { isZipHeader } from '../core/ooxml/docParser';
import { nativeConvertDocToDocx } from '../platform/bridge';

interface TablePresetManagerModalProps {
  isZh?: boolean;
  presets: TableStylePreset[];
  activeDocBaseDocxBase64?: string;
  activeDocTitle?: string;
  onSavePreset: (preset: TableStylePreset) => void;
  onDeletePreset: (id: string) => void;
  onDuplicatePreset: (preset: TableStylePreset) => void;
  onClose: () => void;
}

function borderCss(spec?: TableBorderSpec): string {
  if (!spec || spec.style === 'none' || spec.sizeEighthPt <= 0) return 'none';
  const px = Math.max(1, Math.round((spec.sizeEighthPt / 8) * 1.33));
  const style =
    spec.style === 'double'
      ? 'double'
      : spec.style === 'dashed'
        ? 'dashed'
        : spec.style === 'dotted'
          ? 'dotted'
          : 'solid';
  const color =
    !spec.color || spec.color.toLowerCase() === 'auto'
      ? '#111827'
      : `#${spec.color.replace(/^#/, '')}`;
  return `${px}px ${style} ${color}`;
}

const BORDER_STYLE_OPTIONS: Array<{ value: WordBorderStyle; zh: string; en: string }> = [
  { value: 'none', zh: '无边框 (none)', en: 'None' },
  { value: 'single', zh: '实线 (single)', en: 'Single' },
  { value: 'double', zh: '双线 (double)', en: 'Double' },
  { value: 'dashed', zh: '虚线 (dashed)', en: 'Dashed' },
  { value: 'dotted', zh: '点线 (dotted)', en: 'Dotted' },
  { value: 'thick', zh: '粗线 (thick)', en: 'Thick' },
];

function PresetPreviewTable({ preset }: { preset: TableStylePreset }) {
  const headerBg = preset.headerFillHex ? `#${preset.headerFillHex.replace(/^#/, '')}` : 'transparent';
  const bandBg =
    preset.bandedRows && preset.bandedRowFillHex
      ? `#${preset.bandedRowFillHex.replace(/^#/, '')}`
      : 'transparent';
  const hColor = preset.headerColorHex ? `#${preset.headerColorHex.replace(/^#/, '')}` : 'inherit';
  const bColor = preset.bodyColorHex ? `#${preset.bodyColorHex.replace(/^#/, '')}` : 'inherit';
  const cellPad = `${Math.max(3, Math.round(preset.cellMarginTopTwips / 20))}px ${Math.max(5, Math.round(preset.cellMarginLeftTwips / 20))}px`;

  return (
    <table
      style={{
        width: '100%',
        borderCollapse: 'collapse',
        fontSize: 11,
        borderTop: borderCss(preset.borderTop),
        borderBottom: borderCss(preset.borderBottom),
        borderLeft: borderCss(preset.borderLeft),
        borderRight: borderCss(preset.borderRight),
      }}
    >
      <thead>
        <tr
          style={{
            background: headerBg,
            color: hColor,
            fontWeight: preset.headerBold ? 700 : 400,
            borderBottom:
              preset.headerBottomBorder && preset.headerBottomBorder.style !== 'none'
                ? borderCss(preset.headerBottomBorder)
                : borderCss(preset.borderInsideH),
          }}
        >
          {['方法 / Method', '准确率', '耗时 (ms)'].map((h, i) => (
            <th
              key={h}
              style={{
                padding: cellPad,
                textAlign: preset.headerAlignment === 'both' ? 'left' : (preset.headerAlignment ?? 'center'),
                borderRight: i < 2 ? borderCss(preset.borderInsideV) : 'none',
              }}
            >
              {h}
            </th>
          ))}
        </tr>
      </thead>
      <tbody>
        {[
          ['Baseline', '86.4%', '42.1'],
          ['ArcVault (Ours)', '94.2%', '18.7'],
        ].map((row, rIdx) => (
          <tr
            key={row[0]}
            style={{
              background: rIdx % 2 === 1 ? bandBg : 'transparent',
              color: bColor,
              borderBottom: rIdx === 0 ? borderCss(preset.borderInsideH) : 'none',
            }}
          >
            {row.map((cell, cIdx) => (
              <td
                key={cIdx}
                style={{
                  padding: cellPad,
                  textAlign: preset.bodyAlignment === 'both' ? 'left' : (preset.bodyAlignment ?? 'left'),
                  borderRight: cIdx < 2 ? borderCss(preset.borderInsideV) : 'none',
                }}
              >
                {cell}
              </td>
            ))}
          </tr>
        ))}
      </tbody>
    </table>
  );
}

export const TablePresetManagerModal: React.FC<TablePresetManagerModalProps> = ({
  isZh = true,
  presets,
  activeDocBaseDocxBase64,
  activeDocTitle,
  onSavePreset,
  onDeletePreset,
  onDuplicatePreset,
  onClose,
}) => {
  const fileInputRef = useRef<HTMLInputElement>(null);
  const allPresets = useMemo(() => getAllTableStylePresets(presets), [presets]);
  const [selectedId, setSelectedId] = useState<string>(() => allPresets[0]?.id ?? '');
  const [draft, setDraft] = useState<TableStylePreset | null>(() => {
    const first = allPresets[0];
    return first ? { ...first } : null;
  });
  const [notice, setNotice] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const selectPreset = (p: TableStylePreset) => {
    setSelectedId(p.id);
    setDraft({ ...p });
  };

  const handleImportDocx = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    setNotice(null);
    setBusy(true);
    try {
      let bytes: Uint8Array = new Uint8Array(await file.arrayBuffer());
      if (/\.doc$/i.test(file.name) && !isZipHeader(bytes)) {
        const conv = await nativeConvertDocToDocx(bytes, file.name);
        if (!conv.ok || !conv.docxBytes) {
          throw new Error(conv.message || '请先将 .doc 另存为 .docx 后再提取表格样式');
        }
        bytes = conv.docxBytes;
      }
      if (!isZipHeader(bytes)) {
        throw new Error('请选择有效的 .docx 文件');
      }
      const extracted = await extractTablePresetsFromDocx(bytes, file.name);
      if (extracted.length === 0) {
        setNotice(isZh ? '未在该 .docx 中检测到可提取的自定义表格样式或表格实例。' : 'No custom table styles found.');
        return;
      }
      for (const p of extracted) onSavePreset(p);
      selectPreset(extracted[0]);
      setNotice(
        isZh
          ? `已从 ${file.name} 成功提取 ${extracted.length} 个 Word 表格样式预设。`
          : `Extracted ${extracted.length} table preset(s) from ${file.name}.`,
      );
    } catch (err) {
      setNotice(err instanceof Error ? err.message : String(err));
    } finally {
      setBusy(false);
    }
  };

  const handleExtractFromActiveDoc = async () => {
    if (!activeDocBaseDocxBase64) return;
    setNotice(null);
    setBusy(true);
    try {
      const bin = atob(activeDocBaseDocxBase64);
      const bytes = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
      const extracted = await extractTablePresetsFromDocx(
        bytes,
        activeDocTitle ? `${activeDocTitle}.docx` : 'current.docx',
      );
      if (extracted.length === 0) {
        setNotice(isZh ? '当前文档中没有自定义表格样式或表格实例。' : 'No table styles found in current document.');
        return;
      }
      for (const p of extracted) onSavePreset(p);
      selectPreset(extracted[0]);
      setNotice(isZh ? `已从当前文档提取 ${extracted.length} 个表格样式预设。` : `Extracted ${extracted.length} preset(s).`);
    } catch (err) {
      setNotice(err instanceof Error ? err.message : String(err));
    } finally {
      setBusy(false);
    }
  };

  const handleNewPreset = () => {
    const fresh = createBlankTablePreset(isZh ? '新表格样式预设' : 'New Table Preset');
    onSavePreset(fresh);
    selectPreset(fresh);
  };

  const handleSaveDraft = () => {
    if (!draft) return;
    const now = new Date().toISOString();
    if (draft.isBuiltin) {
      const cloned: TableStylePreset = {
        ...draft,
        id: `tbl_preset_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
        name: `${draft.name} (自定义)`,
        isBuiltin: false,
        source: 'custom',
        createdAt: now,
        updatedAt: now,
      };
      onSavePreset(cloned);
      selectPreset(cloned);
      setNotice(isZh ? '内置预设已另存为自定义表格预设。' : 'Saved copy as custom preset.');
    } else {
      const updated = { ...draft, updatedAt: now };
      onSavePreset(updated);
      setDraft(updated);
      setNotice(isZh ? `已保存表格预设：${updated.name}` : `Saved preset: ${updated.name}`);
    }
  };

  const updateBorder = (
    key:
      | 'borderTop'
      | 'borderBottom'
      | 'borderLeft'
      | 'borderRight'
      | 'borderInsideH'
      | 'borderInsideV'
      | 'headerBottomBorder',
    patch: Partial<TableBorderSpec>,
  ) => {
    if (!draft) return;
    const current = draft[key] ?? { style: 'none', sizeEighthPt: 0, color: 'auto' };
    setDraft({ ...draft, [key]: { ...current, ...patch } });
  };

  const borderRows: Array<{
    key:
      | 'borderTop'
      | 'headerBottomBorder'
      | 'borderBottom'
      | 'borderLeft'
      | 'borderRight'
      | 'borderInsideH'
      | 'borderInsideV';
    zh: string;
    en: string;
  }> = [
    { key: 'borderTop', zh: '上框线 (Top)', en: 'Top' },
    { key: 'headerBottomBorder', zh: '表头下线 (Header Bottom)', en: 'Header Bottom' },
    { key: 'borderBottom', zh: '下框线 (Bottom)', en: 'Bottom' },
    { key: 'borderLeft', zh: '左框线 (Left)', en: 'Left' },
    { key: 'borderRight', zh: '右框线 (Right)', en: 'Right' },
    { key: 'borderInsideH', zh: '内部横线 (InsideH)', en: 'Inside H' },
    { key: 'borderInsideV', zh: '内部竖线 (InsideV)', en: 'Inside V' },
  ];

  return (
    <div className="arc-modal-backdrop" onClick={onClose}>
      <div
        className="arc-modal"
        style={{ maxWidth: 940, width: 'min(96vw, 940px)' }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="arc-modal-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <FileSpreadsheet size={18} color="var(--accent)" />
            <strong>{isZh ? '全局 Word 表格样式预设库与参数编辑器' : 'Global Word Table Style Presets'}</strong>
          </div>
          <button type="button" className="arc-btn" onClick={onClose}>
            <X size={14} />
          </button>
        </div>

        <div className="arc-modal-body" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
          <input
            ref={fileInputRef}
            type="file"
            accept=".docx,.doc"
            style={{ display: 'none' }}
            onChange={handleImportDocx}
          />
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
            <button
              type="button"
              className="arc-btn arc-btn-primary"
              disabled={busy}
              onClick={() => fileInputRef.current?.click()}
            >
              <Upload size={14} />
              <span>{isZh ? '导入 .docx 提取表格样式' : 'Extract from .docx'}</span>
            </button>
            {activeDocBaseDocxBase64 && (
              <button
                type="button"
                className="arc-btn"
                disabled={busy}
                onClick={handleExtractFromActiveDoc}
              >
                <Sparkles size={14} />
                <span>{isZh ? '从当前文档提取' : 'Extract from Current Doc'}</span>
              </button>
            )}
            <button type="button" className="arc-btn" onClick={handleNewPreset}>
              <Plus size={14} />
              <span>{isZh ? '新建表格预设' : 'New Preset'}</span>
            </button>
          </div>

          {notice && (
            <div
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: 8,
                padding: '7px 10px',
                borderRadius: 'var(--arc-radius-sm)',
                background: 'var(--accent-soft)',
                fontSize: 12,
              }}
            >
              <AlertCircle size={14} color="var(--accent)" />
              <span style={{ flex: 1 }}>{notice}</span>
              <button type="button" className="arc-btn" style={{ height: 22 }} onClick={() => setNotice(null)}>
                <X size={12} />
              </button>
            </div>
          )}

          <div style={{ display: 'grid', gridTemplateColumns: 'minmax(240px, 0.9fr) minmax(0, 1.6fr)', gap: 12 }}>
            {/* Preset List */}
            <div
              style={{
                border: '1px solid var(--border-subtle)',
                borderRadius: 'var(--arc-radius-sm)',
                padding: 8,
                maxHeight: 440,
                overflowY: 'auto',
                display: 'flex',
                flexDirection: 'column',
                gap: 8,
                background: 'var(--bg-subtle)',
              }}
            >
              {allPresets.map((p) => {
                const active = p.id === selectedId;
                return (
                  <div
                    key={p.id}
                    onClick={() => selectPreset(p)}
                    style={{
                      padding: 8,
                      borderRadius: 'var(--arc-radius-sm)',
                      border: `1.5px solid ${active ? 'var(--accent)' : 'var(--border-subtle)'}`,
                      background: 'var(--bg-surface)',
                      cursor: 'pointer',
                      display: 'flex',
                      flexDirection: 'column',
                      gap: 6,
                    }}
                  >
                    <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 4 }}>
                      <strong style={{ fontSize: 12 }}>{p.name}</strong>
                      <div style={{ display: 'flex', gap: 3 }}>
                        <span className="arc-badge" style={{ fontSize: 10 }}>
                          {p.isBuiltin
                            ? isZh ? '内置' : 'Built-in'
                            : p.source === 'docx-extracted'
                              ? '.docx'
                              : isZh ? '自定义' : 'Custom'}
                        </span>
                      </div>
                    </div>
                    <PresetPreviewTable preset={p} />
                    <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 4 }}>
                      <button
                        type="button"
                        className="arc-btn"
                        style={{ height: 22, padding: '0 6px', fontSize: 10.5 }}
                        onClick={(e) => {
                          e.stopPropagation();
                          onDuplicatePreset(p);
                        }}
                      >
                        <Copy size={11} />
                        <span>{isZh ? '复制' : 'Clone'}</span>
                      </button>
                      {!p.isBuiltin && (
                        <button
                          type="button"
                          className="arc-btn"
                          style={{ height: 22, padding: '0 6px', color: '#dc2626' }}
                          onClick={(e) => {
                            e.stopPropagation();
                            onDeletePreset(p.id);
                            if (selectedId === p.id) {
                              const fallback = allPresets.find((x) => x.id !== p.id);
                              if (fallback) selectPreset(fallback);
                            }
                          }}
                        >
                          <Trash2 size={11} />
                        </button>
                      )}
                    </div>
                  </div>
                );
              })}
            </div>

            {/* Full Parameter Editor */}
            {draft && (
              <div
                style={{
                  border: '1px solid var(--border-subtle)',
                  borderRadius: 'var(--arc-radius-sm)',
                  padding: 10,
                  maxHeight: 440,
                  overflowY: 'auto',
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 10,
                  background: 'var(--bg-surface)',
                  fontSize: 12,
                }}
              >
                <div style={{ padding: 10, borderRadius: 'var(--arc-radius-sm)', background: 'var(--bg-subtle)' }}>
                  <div style={{ fontSize: 11, color: 'var(--text-muted)', marginBottom: 6 }}>
                    {isZh ? '实时表格样式预览' : 'Live Table Preview'}
                  </div>
                  <PresetPreviewTable preset={draft} />
                </div>

                <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8 }}>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '预设名称' : 'Preset Name'}</span>
                    <input
                      type="text"
                      className="arc-input"
                      value={draft.name}
                      onChange={(e) => setDraft({ ...draft, name: e.target.value })}
                    />
                  </label>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '说明' : 'Description'}</span>
                    <input
                      type="text"
                      className="arc-input"
                      value={draft.description ?? ''}
                      onChange={(e) => setDraft({ ...draft, description: e.target.value })}
                    />
                  </label>
                </div>

                {/* Layout & Margins */}
                <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4, minmax(0, 1fr))', gap: 6 }}>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '表格对齐' : 'Align'}</span>
                    <select
                      className="arc-input"
                      value={draft.alignment}
                      onChange={(e) =>
                        setDraft({ ...draft, alignment: e.target.value as TableStylePreset['alignment'] })
                      }
                    >
                      <option value="left">{isZh ? '左对齐' : 'Left'}</option>
                      <option value="center">{isZh ? '居中' : 'Center'}</option>
                      <option value="right">{isZh ? '右对齐' : 'Right'}</option>
                    </select>
                  </label>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '宽度类型' : 'Width Type'}</span>
                    <select
                      className="arc-input"
                      value={draft.widthType}
                      onChange={(e) =>
                        setDraft({ ...draft, widthType: e.target.value as TableStylePreset['widthType'] })
                      }
                    >
                      <option value="pct">{isZh ? '百分比 (5000=100%)' : 'Percent'}</option>
                      <option value="dxa">{isZh ? '固定 twips' : 'Fixed dxa'}</option>
                      <option value="auto">{isZh ? '自动' : 'Auto'}</option>
                    </select>
                  </label>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '宽度值' : 'Width Val'}</span>
                    <input
                      type="number"
                      className="arc-input"
                      value={draft.widthValue}
                      onChange={(e) => setDraft({ ...draft, widthValue: Number(e.target.value) || 0 })}
                    />
                  </label>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '垂直居中' : 'Cell VAlign'}</span>
                    <select
                      className="arc-input"
                      value={draft.cellVAlign}
                      onChange={(e) =>
                        setDraft({ ...draft, cellVAlign: e.target.value as TableStylePreset['cellVAlign'] })
                      }
                    >
                      <option value="top">{isZh ? '顶部' : 'Top'}</option>
                      <option value="center">{isZh ? '居中' : 'Center'}</option>
                      <option value="bottom">{isZh ? '底部' : 'Bottom'}</option>
                    </select>
                  </label>
                </div>

                <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4, minmax(0, 1fr))', gap: 6 }}>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '上边距(twips)' : 'Pad Top'}</span>
                    <input
                      type="number"
                      className="arc-input"
                      value={draft.cellMarginTopTwips}
                      onChange={(e) =>
                        setDraft({ ...draft, cellMarginTopTwips: Number(e.target.value) || 0 })
                      }
                    />
                  </label>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '下边距(twips)' : 'Pad Bot'}</span>
                    <input
                      type="number"
                      className="arc-input"
                      value={draft.cellMarginBottomTwips}
                      onChange={(e) =>
                        setDraft({ ...draft, cellMarginBottomTwips: Number(e.target.value) || 0 })
                      }
                    />
                  </label>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '左边距(twips)' : 'Pad Left'}</span>
                    <input
                      type="number"
                      className="arc-input"
                      value={draft.cellMarginLeftTwips}
                      onChange={(e) =>
                        setDraft({ ...draft, cellMarginLeftTwips: Number(e.target.value) || 0 })
                      }
                    />
                  </label>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '右边距(twips)' : 'Pad Right'}</span>
                    <input
                      type="number"
                      className="arc-input"
                      value={draft.cellMarginRightTwips}
                      onChange={(e) =>
                        setDraft({ ...draft, cellMarginRightTwips: Number(e.target.value) || 0 })
                      }
                    />
                  </label>
                </div>

                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 14 }}>
                  <label style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                    <input
                      type="checkbox"
                      checked={draft.repeatHeaderRow}
                      onChange={(e) => setDraft({ ...draft, repeatHeaderRow: e.target.checked })}
                    />
                    <span>{isZh ? '跨页重复标题行 (tblHeader)' : 'Repeat Header Row'}</span>
                  </label>
                  <label style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                    <input
                      type="checkbox"
                      checked={draft.cantSplitRows}
                      onChange={(e) => setDraft({ ...draft, cantSplitRows: e.target.checked })}
                    />
                    <span>{isZh ? '禁止行跨页断行 (cantSplit)' : 'Keep Rows Together'}</span>
                  </label>
                  <label style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                    <input
                      type="checkbox"
                      checked={draft.headerBold}
                      onChange={(e) => setDraft({ ...draft, headerBold: e.target.checked })}
                    />
                    <span>{isZh ? '表头加粗' : 'Bold Header'}</span>
                  </label>
                  <label style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                    <input
                      type="checkbox"
                      checked={draft.bandedRows}
                      onChange={(e) => setDraft({ ...draft, bandedRows: e.target.checked })}
                    />
                    <span>{isZh ? '隔行斑马纹' : 'Banded Rows'}</span>
                  </label>
                </div>

                {/* Borders */}
                <div>
                  <div style={{ fontWeight: 600, color: 'var(--text-secondary)', marginBottom: 4 }}>
                    {isZh ? '框线配置（线型 / 线宽 eighth-pt: 4=0.5pt, 12=1.5pt / HEX 颜色）' : 'Borders'}
                  </div>
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
                    {borderRows.map((br) => {
                      const spec = draft[br.key] ?? { style: 'none', sizeEighthPt: 0, color: 'auto' };
                      return (
                        <div
                          key={br.key}
                          style={{ display: 'grid', gridTemplateColumns: '1.3fr 1fr 0.7fr 0.8fr', gap: 6, alignItems: 'center' }}
                        >
                          <span style={{ fontSize: 11.5 }}>{isZh ? br.zh : br.en}</span>
                          <select
                            className="arc-input"
                            style={{ height: 26, fontSize: 11 }}
                            value={spec.style}
                            onChange={(e) =>
                              updateBorder(br.key, {
                                style: e.target.value as WordBorderStyle,
                                sizeEighthPt: e.target.value === 'none' ? 0 : spec.sizeEighthPt || 4,
                                color: e.target.value === 'none' ? 'auto' : spec.color === 'auto' ? '000000' : spec.color,
                              })
                            }
                          >
                            {BORDER_STYLE_OPTIONS.map((opt) => (
                              <option key={opt.value} value={opt.value}>
                                {isZh ? opt.zh : opt.en}
                              </option>
                            ))}
                          </select>
                          <input
                            type="number"
                            className="arc-input"
                            style={{ height: 26, fontSize: 11 }}
                            disabled={spec.style === 'none'}
                            value={spec.sizeEighthPt}
                            onChange={(e) =>
                              updateBorder(br.key, { sizeEighthPt: Number(e.target.value) || 0 })
                            }
                            placeholder="4"
                          />
                          <input
                            type="text"
                            className="arc-input"
                            style={{ height: 26, fontSize: 11 }}
                            disabled={spec.style === 'none'}
                            value={spec.color}
                            onChange={(e) => updateBorder(br.key, { color: e.target.value })}
                            placeholder="000000"
                          />
                        </div>
                      );
                    })}
                  </div>
                </div>

                {/* Shading & Typography */}
                <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, minmax(0, 1fr))', gap: 6 }}>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '表头底纹 HEX' : 'Header Fill'}</span>
                    <input
                      type="text"
                      className="arc-input"
                      value={draft.headerFillHex ?? ''}
                      onChange={(e) => setDraft({ ...draft, headerFillHex: e.target.value || undefined })}
                      placeholder="F3F4F6"
                    />
                  </label>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '斑马纹底纹 HEX' : 'Band Fill'}</span>
                    <input
                      type="text"
                      className="arc-input"
                      disabled={!draft.bandedRows}
                      value={draft.bandedRowFillHex ?? ''}
                      onChange={(e) => setDraft({ ...draft, bandedRowFillHex: e.target.value || undefined })}
                      placeholder="F8FAFC"
                    />
                  </label>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '表头文字对齐' : 'Header Align'}</span>
                    <select
                      className="arc-input"
                      value={draft.headerAlignment ?? 'center'}
                      onChange={(e) =>
                        setDraft({
                          ...draft,
                          headerAlignment: e.target.value as TableStylePreset['headerAlignment'],
                        })
                      }
                    >
                      <option value="left">{isZh ? '左对齐' : 'Left'}</option>
                      <option value="center">{isZh ? '居中' : 'Center'}</option>
                      <option value="right">{isZh ? '右对齐' : 'Right'}</option>
                    </select>
                  </label>
                </div>

                <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4, minmax(0, 1fr))', gap: 6 }}>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '正文中文字体' : 'Body CN Font'}</span>
                    <input
                      type="text"
                      className="arc-input"
                      value={draft.bodyFontEastAsia ?? ''}
                      onChange={(e) => setDraft({ ...draft, bodyFontEastAsia: e.target.value || undefined })}
                      placeholder="宋体"
                    />
                  </label>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '正文西文字体' : 'Body EN Font'}</span>
                    <input
                      type="text"
                      className="arc-input"
                      value={draft.bodyFontAscii ?? ''}
                      onChange={(e) => setDraft({ ...draft, bodyFontAscii: e.target.value || undefined })}
                      placeholder="Times New Roman"
                    />
                  </label>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '正文字号 (pt)' : 'Body Size (pt)'}</span>
                    <input
                      type="number"
                      step="0.5"
                      className="arc-input"
                      value={draft.bodyFontSizeHalfPt ? draft.bodyFontSizeHalfPt / 2 : ''}
                      onChange={(e) => {
                        const pt = Number(e.target.value);
                        setDraft({
                          ...draft,
                          bodyFontSizeHalfPt: Number.isFinite(pt) && pt > 0 ? Math.round(pt * 2) : undefined,
                        });
                      }}
                      placeholder="10.5"
                    />
                  </label>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '正文对齐' : 'Body Align'}</span>
                    <select
                      className="arc-input"
                      value={draft.bodyAlignment ?? 'left'}
                      onChange={(e) =>
                        setDraft({
                          ...draft,
                          bodyAlignment: e.target.value as TableStylePreset['bodyAlignment'],
                        })
                      }
                    >
                      <option value="left">{isZh ? '左对齐' : 'Left'}</option>
                      <option value="center">{isZh ? '居中' : 'Center'}</option>
                      <option value="right">{isZh ? '右对齐' : 'Right'}</option>
                    </select>
                  </label>
                </div>

                <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
                  <button type="button" className="arc-btn arc-btn-primary" onClick={handleSaveDraft}>
                    <Check size={14} />
                    <span>{draft.isBuiltin ? (isZh ? '另存为自定义预设' : 'Save as Custom') : isZh ? '保存修改' : 'Save Changes'}</span>
                  </button>
                </div>
              </div>
            )}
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
