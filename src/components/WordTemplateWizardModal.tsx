import React, { useMemo, useState } from 'react';
import { Check, FileSpreadsheet, Layers, Scissors, Sparkles, X } from 'lucide-react';
import type {
  DocxCoreProperties,
  TableStylePreset,
  TemplateRoleKey,
  WordParagraphRoleKey,
  WordParagraphStyleSpec,
} from '../types/archive';
import type { WordTemplateInspectionResult } from '../core/ooxml/templateEngine';
import {
  extractTablePresetFromSampleXml,
  getAllTableStylePresets,
} from '../core/ooxml/tableQuoteEngine';

interface WordTemplateWizardModalProps {
  isZh?: boolean;
  inspection: WordTemplateInspectionResult;
  initialName?: string;
  initialDescription?: string;
  tableStylePresets?: TableStylePreset[];
  initialDefaultTablePresetId?: string;
  onExtractTablePreset?: (preset: TableStylePreset) => void;
  onConfirm: (result: {
    name: string;
    description: string;
    coverEndBlockIndex: number;
    assignments: Partial<Record<TemplateRoleKey, number>>;
    roleStyleOverrides: Partial<Record<WordParagraphRoleKey, WordParagraphStyleSpec>>;
    defaultTablePresetId?: string;
    coreProperties: DocxCoreProperties;
  }) => Promise<void> | void;
  onClose: () => void;
}

const ROLE_META: Array<{
  key: TemplateRoleKey;
  zh: string;
  en: string;
  isTable?: boolean;
}> = [
  { key: 'h1', zh: '一级标题 H1', en: 'Heading 1' },
  { key: 'h2', zh: '二级标题 H2', en: 'Heading 2' },
  { key: 'h3', zh: '三级标题 H3', en: 'Heading 3' },
  { key: 'h4', zh: '四级标题 H4', en: 'Heading 4' },
  { key: 'h5', zh: '五级标题 H5', en: 'Heading 5' },
  { key: 'body', zh: '正文段落', en: 'Body Text' },
  { key: 'bodyIndent', zh: '首行缩进正文', en: 'Indented Body' },
  { key: 'zhAbstractTitle', zh: '中文摘要标题', en: 'ZH Abstract Title' },
  { key: 'zhAbstractBody', zh: '中文摘要正文', en: 'ZH Abstract Body' },
  { key: 'zhAbstractKeywords', zh: '中文摘要关键词', en: 'ZH Keywords' },
  { key: 'enAbstractTitle', zh: '英文摘要标题', en: 'EN Abstract Title' },
  { key: 'enAbstractBody', zh: '英文摘要正文', en: 'EN Abstract Body' },
  { key: 'enAbstractKeywords', zh: '英文摘要关键词', en: 'EN Keywords' },
  { key: 'refAckTitle', zh: '目录/参考文献/致谢标题', en: 'TOC / Ref / Ack Title' },
  { key: 'refBody', zh: '参考文献正文', en: 'Reference Body' },
  { key: 'longQuote', zh: '长引用块', en: 'Long Quote' },
  { key: 'table', zh: '表格范例', en: 'Table Sample', isTable: true },
];

function summarizeSpec(spec?: WordParagraphStyleSpec, isZh = true): string {
  if (!spec) return '';
  const parts: string[] = [];
  if (spec.fontEastAsia || spec.fontAscii) {
    parts.push([spec.fontEastAsia, spec.fontAscii].filter(Boolean).join('/'));
  }
  if (spec.fontSizeHalfPt) {
    parts.push(`${spec.fontSizeHalfPt / 2}pt`);
  }
  if (spec.bold) parts.push(isZh ? '粗体' : 'B');
  if (spec.italic) parts.push(isZh ? '斜体' : 'I');
  if (spec.alignment) parts.push(spec.alignment);
  if (spec.firstLineChars) parts.push(isZh ? `首行${spec.firstLineChars / 100}字` : `indent ${spec.firstLineChars / 100}ch`);
  else if (spec.firstLineIndentTwips) {
    parts.push(isZh ? `首行${Math.round(spec.firstLineIndentTwips / 20)}pt` : `indent ${Math.round(spec.firstLineIndentTwips / 20)}pt`);
  }
  return parts.join(' · ');
}

export const WordTemplateWizardModal: React.FC<WordTemplateWizardModalProps> = ({
  isZh = true,
  inspection,
  initialName,
  initialDescription,
  tableStylePresets = [],
  initialDefaultTablePresetId,
  onExtractTablePreset,
  onConfirm,
  onClose,
}) => {
  const [name, setName] = useState(
    initialName ?? inspection.sourceFileName.replace(/\.docx?$/i, ''),
  );
  const [description, setDescription] = useState(initialDescription ?? '');
  const [coverEndBlockIndex, setCoverEndBlockIndex] = useState(
    inspection.detectedCoverEndIndex,
  );
  const [assignments, setAssignments] = useState<Partial<Record<TemplateRoleKey, number>>>(
    () => ({ ...inspection.initialAssignments }),
  );
  const [activeRole, setActiveRole] = useState<TemplateRoleKey>('h1');
  const [roleStyleOverrides, setRoleStyleOverrides] = useState<
    Partial<Record<WordParagraphRoleKey, WordParagraphStyleSpec>>
  >({});
  const [defaultTablePresetId, setDefaultTablePresetId] = useState<string>(
    initialDefaultTablePresetId ?? '',
  );
  const allTablePresets = useMemo(
    () => getAllTableStylePresets(tableStylePresets),
    [tableStylePresets],
  );
  const [coreProps, setCoreProps] = useState<DocxCoreProperties>(() => ({
    ...inspection.coreProperties,
  }));
  const [inspectorTab, setInspectorTab] = useState<'styles' | 'core' | 'cover'>('styles');
  const [visibleCount, setVisibleCount] = useState(() =>
    Math.min(inspection.candidates.length, Math.max(80, inspection.detectedCoverEndIndex + 30)),
  );
  const [saving, setSaving] = useState(false);

  const candidateByIdx = useMemo(() => {
    const map = new Map<number, (typeof inspection.candidates)[number]>();
    for (const c of inspection.candidates) map.set(c.blockIndex, c);
    return map;
  }, [inspection.candidates]);

  const activeParagraphRole: WordParagraphRoleKey | null =
    activeRole === 'table' ? null : activeRole;

  const activeSpec: WordParagraphStyleSpec = useMemo(() => {
    if (!activeParagraphRole) return {};
    const override = roleStyleOverrides[activeParagraphRole];
    const assignedIdx = assignments[activeParagraphRole];
    const base = assignedIdx !== undefined ? candidateByIdx.get(assignedIdx)?.resolvedSpec : undefined;
    return { ...(base ?? {}), ...(override ?? {}) };
  }, [activeParagraphRole, roleStyleOverrides, assignments, candidateByIdx]);

  const updateActiveSpec = (patch: Partial<WordParagraphStyleSpec>) => {
    if (!activeParagraphRole) return;
    setRoleStyleOverrides((prev) => ({
      ...prev,
      [activeParagraphRole]: {
        ...activeSpec,
        ...patch,
        rawPPrXml: undefined,
        rawRPrXml: undefined,
      },
    }));
  };

  const rolesAtBlock = useMemo(() => {
    const map = new Map<number, TemplateRoleKey[]>();
    for (const [role, idx] of Object.entries(assignments) as Array<[TemplateRoleKey, number | undefined]>) {
      if (idx === undefined) continue;
      const list = map.get(idx) ?? [];
      list.push(role);
      map.set(idx, list);
    }
    return map;
  }, [assignments]);

  const visibleCandidates = inspection.candidates.slice(0, visibleCount);

  const handleAssignBlock = (blockIndex: number, kind: string) => {
    if (activeRole === 'table' && kind !== 'table') return;
    if (activeRole !== 'table' && kind === 'table') {
      setAssignments((prev) => ({ ...prev, table: blockIndex }));
      setActiveRole('table');
      return;
    }
    setAssignments((prev) => ({ ...prev, [activeRole]: blockIndex }));
    if (activeRole !== 'table') {
      setRoleStyleOverrides((prev) => {
        const next = { ...prev };
        delete next[activeRole];
        return next;
      });
    }
  };

  const handleSubmit = async () => {
    if (saving) return;
    setSaving(true);
    try {
      await onConfirm({
        name: name.trim() || inspection.sourceFileName.replace(/\.docx?$/i, '') || 'Word 模板',
        description: description.trim(),
        coverEndBlockIndex,
        assignments,
        roleStyleOverrides,
        defaultTablePresetId: defaultTablePresetId || undefined,
        coreProperties: coreProps,
      });
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="arc-modal-backdrop" onClick={onClose}>
      <div
        className="arc-modal"
        style={{ maxWidth: 880, width: 'min(95vw, 880px)' }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="arc-modal-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <Sparkles size={18} color="var(--accent)" />
            <strong>
              {isZh
                ? 'Word 学校模板导入 · 范例样式提取向导'
                : 'Word Template Wizard · Exemplar Style Extractor'}
            </strong>
          </div>
          <button type="button" className="arc-btn" onClick={onClose}>
            <X size={14} />
          </button>
        </div>

        <div className="arc-modal-body" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(2, minmax(0, 1fr))', gap: 10 }}>
            <div>
              <label style={{ display: 'block', fontSize: 12, fontWeight: 600, color: 'var(--text-secondary)', marginBottom: 4 }}>
                {isZh ? '模板名称' : 'Template Name'}
              </label>
              <input
                type="text"
                className="arc-input"
                value={name}
                onChange={(e) => setName(e.target.value)}
                style={{ width: '100%' }}
              />
            </div>
            <div>
              <label style={{ display: 'block', fontSize: 12, fontWeight: 600, color: 'var(--text-secondary)', marginBottom: 4 }}>
                {isZh ? '备注说明（可选）' : 'Description (optional)'}
              </label>
              <input
                type="text"
                className="arc-input"
                value={description}
                onChange={(e) => setDescription(e.target.value)}
                placeholder={isZh ? '例如：某大学2026硕士学位论文格式' : 'e.g. University Thesis 2026'}
                style={{ width: '100%' }}
              />
            </div>
          </div>

          {/* Role chips */}
          <div>
            <div style={{ fontSize: 12, color: 'var(--text-secondary)', marginBottom: 6 }}>
              {isZh
                ? '1. 选择要标定的样式角色，再点击下方对应范例段落（已根据样式名/大纲级/缩进自动预标）：'
                : '1. Select a style role chip, then click an exemplar block below (auto-pretagged):'}
            </div>
            <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
              {ROLE_META.map((r) => {
                const isActive = activeRole === r.key;
                const assignedIdx = assignments[r.key];
                const isSet = assignedIdx !== undefined || (r.key !== 'table' && Boolean(roleStyleOverrides[r.key]));
                return (
                  <button
                    key={r.key}
                    type="button"
                    className={`arc-btn ${isActive ? 'arc-btn-primary' : ''}`}
                    style={{
                      height: 28,
                      padding: '0 9px',
                      fontSize: 11.5,
                      borderColor: isSet && !isActive ? 'var(--accent)' : undefined,
                    }}
                    onClick={() => setActiveRole(r.key)}
                  >
                    {r.isTable ? <FileSpreadsheet size={12} /> : <Layers size={12} />}
                    <span>{isZh ? r.zh : r.en}</span>
                    {assignedIdx !== undefined && (
                      <span style={{ opacity: 0.85, fontSize: 10.5 }}>#{assignedIdx + 1}</span>
                    )}
                  </button>
                );
              })}
            </div>
          </div>

          <div style={{ display: 'grid', gridTemplateColumns: 'minmax(0, 1.35fr) minmax(260px, 1fr)', gap: 12 }}>
            {/* Left: Exemplar Block Picker */}
            <div
              style={{
                border: '1px solid var(--border-subtle)',
                borderRadius: 'var(--arc-radius-sm)',
                padding: 8,
                maxHeight: 330,
                overflowY: 'auto',
                display: 'flex',
                flexDirection: 'column',
                gap: 5,
                background: 'var(--bg-subtle)',
              }}
            >
              {visibleCandidates.map((cand) => {
                const isCover = cand.blockIndex < coverEndBlockIndex;
                const assignedRoles = rolesAtBlock.get(cand.blockIndex) ?? [];
                const isCurrentAssigned = assignments[activeRole] === cand.blockIndex;
                const specText =
                  cand.kind === 'table'
                    ? cand.tableStyleId
                      ? `TableStyle: ${cand.tableStyleId}`
                      : isZh
                        ? '表格范例'
                        : 'Table'
                    : summarizeSpec(cand.resolvedSpec, isZh);

                return (
                  <div
                    key={cand.blockIndex}
                    onClick={() => handleAssignBlock(cand.blockIndex, cand.kind)}
                    style={{
                      padding: '6px 9px',
                      borderRadius: 'var(--arc-radius-sm)',
                      border: `1.5px solid ${isCurrentAssigned ? 'var(--accent)' : 'var(--border-subtle)'}`,
                      background: isCover ? 'var(--bg-muted, var(--bg-subtle))' : 'var(--bg-surface)',
                      cursor: 'pointer',
                      display: 'flex',
                      flexDirection: 'column',
                      gap: 3,
                    }}
                  >
                    <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 6 }}>
                      <div style={{ fontSize: 12, fontWeight: 500, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                        <span style={{ color: 'var(--text-muted)', marginRight: 6 }}>#{cand.blockIndex + 1}</span>
                        {cand.previewText || (isZh ? '[空行 / 分隔块]' : '[Blank / Break]')}
                      </div>
                      <div style={{ display: 'flex', gap: 4, flexShrink: 0 }}>
                        {isCover && (
                          <span className="arc-badge" style={{ fontSize: 10 }}>
                            {isZh ? '封面区' : 'Cover'}
                          </span>
                        )}
                        {assignedRoles.map((rk) => {
                          const meta = ROLE_META.find((r) => r.key === rk);
                          return (
                            <span
                              key={rk}
                              className="arc-badge"
                              style={{
                                fontSize: 10,
                                background: 'var(--accent-soft)',
                                color: 'var(--accent)',
                              }}
                            >
                              {meta ? (isZh ? meta.zh : meta.en) : rk.toUpperCase()}
                            </span>
                          );
                        })}
                      </div>
                    </div>
                    {(cand.pStyleId || specText) && (
                      <div style={{ fontSize: 10.5, color: 'var(--text-muted)' }}>
                        {cand.pStyleId ? `[${cand.pStyleId}] ` : ''}
                        {specText}
                      </div>
                    )}
                  </div>
                );
              })}

              {visibleCount < inspection.candidates.length && (
                <div style={{ display: 'flex', gap: 6, marginTop: 4 }}>
                  <button
                    type="button"
                    className="arc-btn"
                    style={{ height: 26, fontSize: 11 }}
                    onClick={() =>
                      setVisibleCount((v) => Math.min(inspection.candidates.length, v + 80))
                    }
                  >
                    {isZh ? '展开更多 (+80)' : 'Show +80'}
                  </button>
                  <button
                    type="button"
                    className="arc-btn"
                    style={{ height: 26, fontSize: 11 }}
                    onClick={() => setVisibleCount(inspection.candidates.length)}
                  >
                    {isZh ? `全部 (${inspection.candidates.length})` : `All (${inspection.candidates.length})`}
                  </button>
                </div>
              )}
            </div>

            {/* Right: Style / Core.xml / Cover Inspector */}
            <div
              style={{
                border: '1px solid var(--border-subtle)',
                borderRadius: 'var(--arc-radius-sm)',
                padding: 10,
                display: 'flex',
                flexDirection: 'column',
                gap: 8,
                background: 'var(--bg-surface)',
              }}
            >
              <div style={{ display: 'flex', gap: 4 }}>
                <button
                  type="button"
                  className={`arc-btn ${inspectorTab === 'styles' ? 'arc-btn-primary' : ''}`}
                  style={{ height: 26, fontSize: 11.5, flex: 1 }}
                  onClick={() => setInspectorTab('styles')}
                >
                  {isZh ? '样式详情' : 'Style'}
                </button>
                <button
                  type="button"
                  className={`arc-btn ${inspectorTab === 'core' ? 'arc-btn-primary' : ''}`}
                  style={{ height: 26, fontSize: 11.5, flex: 1 }}
                  onClick={() => setInspectorTab('core')}
                >
                  {isZh ? '文件属性' : 'Core Props'}
                </button>
                <button
                  type="button"
                  className={`arc-btn ${inspectorTab === 'cover' ? 'arc-btn-primary' : ''}`}
                  style={{ height: 26, fontSize: 11.5, flex: 1 }}
                  onClick={() => setInspectorTab('cover')}
                >
                  <Scissors size={11} />
                  <span>{isZh ? '封面切分' : 'Cover'}</span>
                </button>
              </div>

              {inspectorTab === 'styles' && (
                activeRole === 'table' ? (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8, fontSize: 12, color: 'var(--text-secondary)', lineHeight: 1.5 }}>
                    <div>
                      <strong>{isZh ? '已选表格范例：' : 'Selected Table:'}</strong>
                      {assignments.table !== undefined ? `#${assignments.table + 1}` : isZh ? '未指定（使用默认网格表）' : 'None'}
                    </div>
                    {assignments.table !== undefined && (
                      <div>
                        <div>
                          tblStyle: <code>{candidateByIdx.get(assignments.table)?.tableStyleId ?? 'Default'}</code>
                        </div>
                        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginTop: 6 }}>
                          {onExtractTablePreset && (
                            <button
                              type="button"
                              className="arc-btn arc-btn-primary"
                              style={{ height: 26, fontSize: 11 }}
                              onClick={() => {
                                const cand = candidateByIdx.get(assignments.table!);
                                if (!cand) return;
                                const extracted = extractTablePresetFromSampleXml(
                                  cand.rawXml,
                                  `${name.trim() || '模板'} 默认表格样式`,
                                  inspection.sourceFileName,
                                );
                                if (extracted) {
                                  onExtractTablePreset(extracted);
                                  setDefaultTablePresetId(extracted.id);
                                }
                              }}
                            >
                              {isZh ? '提取为全局预设并绑定' : 'Extract & Bind Preset'}
                            </button>
                          )}
                          <button
                            type="button"
                            className="arc-btn"
                            style={{ height: 26, fontSize: 11 }}
                            onClick={() =>
                              setAssignments((prev) => {
                                const next = { ...prev };
                                delete next.table;
                                return next;
                              })
                            }
                          >
                            {isZh ? '清除范例绑定' : 'Clear Sample'}
                          </button>
                        </div>
                      </div>
                    )}
                    <label style={{ display: 'flex', flexDirection: 'column', gap: 4, marginTop: 4 }}>
                      <span style={{ fontWeight: 600 }}>
                        {isZh ? '绑定模板默认表格预设' : 'Default Table Preset'}
                      </span>
                      <select
                        className="arc-input"
                        value={defaultTablePresetId}
                        onChange={(e) => setDefaultTablePresetId(e.target.value)}
                      >
                        <option value="">
                          {isZh ? '使用模板原表格范例 XML（不强制预设）' : 'Use template sample XML'}
                        </option>
                        {allTablePresets.map((p) => (
                          <option key={p.id} value={p.id}>
                            {p.name}
                          </option>
                        ))}
                      </select>
                    </label>
                  </div>
                ) : (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 6, fontSize: 11.5 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                      <strong style={{ color: 'var(--accent)' }}>
                        {ROLE_META.find((r) => r.key === activeRole)?.[isZh ? 'zh' : 'en']}
                      </strong>
                      {assignments[activeRole] !== undefined && (
                        <button
                          type="button"
                          className="arc-btn"
                          style={{ height: 22, fontSize: 10.5, padding: '0 6px' }}
                          onClick={() =>
                            setAssignments((prev) => {
                              const next = { ...prev };
                              delete next[activeRole];
                              return next;
                            })
                          }
                        >
                          {isZh ? '清除绑定' : 'Clear'}
                        </button>
                      )}
                    </div>
                    <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 6 }}>
                      <label>
                        <span style={{ color: 'var(--text-muted)' }}>{isZh ? '中文字体' : 'EastAsia Font'}</span>
                        <input
                          type="text"
                          className="arc-input"
                          value={activeSpec.fontEastAsia ?? ''}
                          onChange={(e) => updateActiveSpec({ fontEastAsia: e.target.value || undefined })}
                          placeholder="宋体 / 黑体"
                        />
                      </label>
                      <label>
                        <span style={{ color: 'var(--text-muted)' }}>{isZh ? '西文字体' : 'ASCII Font'}</span>
                        <input
                          type="text"
                          className="arc-input"
                          value={activeSpec.fontAscii ?? ''}
                          onChange={(e) => updateActiveSpec({ fontAscii: e.target.value || undefined })}
                          placeholder="Times New Roman"
                        />
                      </label>
                      <label>
                        <span style={{ color: 'var(--text-muted)' }}>{isZh ? '字号 (pt)' : 'Size (pt)'}</span>
                        <input
                          type="number"
                          step="0.5"
                          className="arc-input"
                          value={activeSpec.fontSizeHalfPt ? activeSpec.fontSizeHalfPt / 2 : ''}
                          onChange={(e) => {
                            const pt = Number(e.target.value);
                            updateActiveSpec({
                              fontSizeHalfPt: Number.isFinite(pt) && pt > 0 ? Math.round(pt * 2) : undefined,
                            });
                          }}
                          placeholder="12"
                        />
                      </label>
                      <label>
                        <span style={{ color: 'var(--text-muted)' }}>{isZh ? '对齐方式' : 'Alignment'}</span>
                        <select
                          className="arc-input"
                          value={activeSpec.alignment ?? ''}
                          onChange={(e) =>
                            updateActiveSpec({
                              alignment: (e.target.value || undefined) as WordParagraphStyleSpec['alignment'],
                            })
                          }
                        >
                          <option value="">{isZh ? '默认' : 'Default'}</option>
                          <option value="left">{isZh ? '左对齐' : 'Left'}</option>
                          <option value="center">{isZh ? '居中' : 'Center'}</option>
                          <option value="right">{isZh ? '右对齐' : 'Right'}</option>
                          <option value="both">{isZh ? '两端对齐' : 'Justify'}</option>
                        </select>
                      </label>
                      <label>
                        <span style={{ color: 'var(--text-muted)' }}>{isZh ? '首行缩进 (twips)' : 'First Line (twips)'}</span>
                        <input
                          type="number"
                          className="arc-input"
                          value={activeSpec.firstLineIndentTwips ?? ''}
                          onChange={(e) => {
                            const v = e.target.value === '' ? undefined : Number(e.target.value);
                            updateActiveSpec({ firstLineIndentTwips: Number.isFinite(v) ? v : undefined });
                          }}
                          placeholder="480"
                        />
                      </label>
                      <label>
                        <span style={{ color: 'var(--text-muted)' }}>{isZh ? '左缩进 (twips)' : 'Left Indent (twips)'}</span>
                        <input
                          type="number"
                          className="arc-input"
                          value={activeSpec.leftIndentTwips ?? ''}
                          onChange={(e) => {
                            const v = e.target.value === '' ? undefined : Number(e.target.value);
                            updateActiveSpec({ leftIndentTwips: Number.isFinite(v) ? v : undefined });
                          }}
                          placeholder="0"
                        />
                      </label>
                      <label>
                        <span style={{ color: 'var(--text-muted)' }}>{isZh ? '段前距 (twips)' : 'Space Before'}</span>
                        <input
                          type="number"
                          className="arc-input"
                          value={activeSpec.spaceBeforeTwips ?? ''}
                          onChange={(e) => {
                            const v = e.target.value === '' ? undefined : Number(e.target.value);
                            updateActiveSpec({ spaceBeforeTwips: Number.isFinite(v) ? v : undefined });
                          }}
                        />
                      </label>
                      <label>
                        <span style={{ color: 'var(--text-muted)' }}>{isZh ? '段后距 (twips)' : 'Space After'}</span>
                        <input
                          type="number"
                          className="arc-input"
                          value={activeSpec.spaceAfterTwips ?? ''}
                          onChange={(e) => {
                            const v = e.target.value === '' ? undefined : Number(e.target.value);
                            updateActiveSpec({ spaceAfterTwips: Number.isFinite(v) ? v : undefined });
                          }}
                        />
                      </label>
                    </div>
                    <div style={{ display: 'flex', gap: 12, marginTop: 2 }}>
                      <label style={{ display: 'flex', alignItems: 'center', gap: 4 }}>
                        <input
                          type="checkbox"
                          checked={Boolean(activeSpec.bold)}
                          onChange={(e) => updateActiveSpec({ bold: e.target.checked })}
                        />
                        <span>{isZh ? '加粗' : 'Bold'}</span>
                      </label>
                      <label style={{ display: 'flex', alignItems: 'center', gap: 4 }}>
                        <input
                          type="checkbox"
                          checked={Boolean(activeSpec.italic)}
                          onChange={(e) => updateActiveSpec({ italic: e.target.checked })}
                        />
                        <span>{isZh ? '斜体' : 'Italic'}</span>
                      </label>
                    </div>
                    {(activeSpec.basedOn || activeSpec.nextStyleId) && (
                      <div style={{ color: 'var(--text-muted)', fontSize: 10.5 }}>
                        basedOn: {activeSpec.basedOn ?? '-'} · next: {activeSpec.nextStyleId ?? '-'}
                      </div>
                    )}
                  </div>
                )
              )}

              {inspectorTab === 'core' && (
                <div style={{ display: 'flex', flexDirection: 'column', gap: 6, fontSize: 11.5 }}>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '文档标题 (dc:title)' : 'Title'}</span>
                    <input
                      type="text"
                      className="arc-input"
                      value={coreProps.title ?? ''}
                      onChange={(e) => setCoreProps((p) => ({ ...p, title: e.target.value }))}
                    />
                  </label>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '作者 (dc:creator)' : 'Author'}</span>
                    <input
                      type="text"
                      className="arc-input"
                      value={coreProps.creator ?? ''}
                      onChange={(e) => setCoreProps((p) => ({ ...p, creator: e.target.value }))}
                    />
                  </label>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '最后修改者 (cp:lastModifiedBy)' : 'Last Modified By'}</span>
                    <input
                      type="text"
                      className="arc-input"
                      value={coreProps.lastModifiedBy ?? ''}
                      onChange={(e) => setCoreProps((p) => ({ ...p, lastModifiedBy: e.target.value }))}
                    />
                  </label>
                  <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 6 }}>
                    <label>
                      <span style={{ color: 'var(--text-muted)' }}>{isZh ? '修订号 (cp:revision)' : 'Revision'}</span>
                      <input
                        type="text"
                        className="arc-input"
                        value={coreProps.revision ?? ''}
                        onChange={(e) => setCoreProps((p) => ({ ...p, revision: e.target.value }))}
                      />
                    </label>
                    <label>
                      <span style={{ color: 'var(--text-muted)' }}>{isZh ? '类别 (cp:category)' : 'Category'}</span>
                      <input
                        type="text"
                        className="arc-input"
                        value={coreProps.category ?? ''}
                        onChange={(e) => setCoreProps((p) => ({ ...p, category: e.target.value }))}
                      />
                    </label>
                  </div>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '主题 (dc:subject)' : 'Subject'}</span>
                    <input
                      type="text"
                      className="arc-input"
                      value={coreProps.subject ?? ''}
                      onChange={(e) => setCoreProps((p) => ({ ...p, subject: e.target.value }))}
                    />
                  </label>
                  <label>
                    <span style={{ color: 'var(--text-muted)' }}>{isZh ? '关键词 (cp:keywords)' : 'Keywords'}</span>
                    <input
                      type="text"
                      className="arc-input"
                      value={coreProps.keywords ?? ''}
                      onChange={(e) => setCoreProps((p) => ({ ...p, keywords: e.target.value }))}
                    />
                  </label>
                </div>
              )}

              {inspectorTab === 'cover' && (
                <div style={{ display: 'flex', flexDirection: 'column', gap: 8, fontSize: 12 }}>
                  <div style={{ color: 'var(--text-secondary)' }}>
                    {isZh
                      ? `前 ${coverEndBlockIndex} 个块将作为模板自带封面无损封存（可选在导出时使用「模板封面」或保留「原文档封面」）。`
                      : `First ${coverEndBlockIndex} block(s) will be sealed as the template cover.`}
                  </div>
                  <label style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                    <span>{isZh ? '封面结束块索引：' : 'Cover end block:'}</span>
                    <input
                      type="number"
                      min={0}
                      max={inspection.candidates.length}
                      className="arc-input"
                      style={{ width: 90 }}
                      value={coverEndBlockIndex}
                      onChange={(e) =>
                        setCoverEndBlockIndex(
                          Math.max(
                            0,
                            Math.min(inspection.candidates.length, Number(e.target.value) || 0),
                          ),
                        )
                      }
                    />
                  </label>
                  <button
                    type="button"
                    className="arc-btn"
                    onClick={() => setCoverEndBlockIndex(0)}
                  >
                    {isZh ? '不封存模板封面（设为 0）' : 'No Template Cover (0)'}
                  </button>
                </div>
              )}
            </div>
          </div>
        </div>

        <div className="arc-modal-footer">
          <button type="button" className="arc-btn" onClick={onClose}>
            {isZh ? '取消' : 'Cancel'}
          </button>
          <button
            type="button"
            className="arc-btn arc-btn-primary"
            disabled={saving}
            onClick={handleSubmit}
          >
            <Check size={14} />
            <span>
              {saving
                ? isZh
                  ? '正在保存到 CAS 模板库...'
                  : 'Saving to CAS...'
                : isZh
                  ? '保存为 Word 导出模板'
                  : 'Save Word Export Template'}
            </span>
          </button>
        </div>
      </div>
    </div>
  );
};
