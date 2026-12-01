import React, { useRef, useState } from 'react';
import { AlertCircle, Check, Quote, Sparkles, Upload, X } from 'lucide-react';
import type {
  ExportTemplate,
  LongQuoteConfig,
  LongQuoteStyleSpec,
} from '../types/archive';
import {
  DEFAULT_LONG_QUOTE_CONFIG,
  extractLongQuoteStyleFromDocx,
  extractLongQuoteStyleFromTemplate,
} from '../core/ooxml/tableQuoteEngine';
import { isZipHeader } from '../core/ooxml/docParser';
import { nativeConvertDocToDocx } from '../platform/bridge';

interface LongQuoteConfigModalProps {
  isZh?: boolean;
  config: LongQuoteConfig;
  templates: ExportTemplate[];
  activeDocBaseDocxBase64?: string;
  onSave: (next: LongQuoteConfig) => void;
  onClose: () => void;
}

export const LongQuoteConfigModal: React.FC<LongQuoteConfigModalProps> = ({
  isZh = true,
  config,
  templates,
  activeDocBaseDocxBase64,
  onSave,
  onClose,
}) => {
  const fileInputRef = useRef<HTMLInputElement>(null);
  const [draft, setDraft] = useState<LongQuoteConfig>(() => ({
    ...DEFAULT_LONG_QUOTE_CONFIG,
    ...config,
    style: { ...DEFAULT_LONG_QUOTE_CONFIG.style, ...config.style },
  }));
  const [selectedTplId, setSelectedTplId] = useState<string>('');
  const [notice, setNotice] = useState<string | null>(null);

  const wordTemplatesWithQuote = templates.filter(
    (t) => t.kind === 'word' && Boolean(t.word?.roleStyles.longQuote),
  );

  const updateStyle = (patch: Partial<LongQuoteStyleSpec>) => {
    setDraft((prev) => ({
      ...prev,
      style: { ...prev.style, ...patch },
    }));
  };

  const handleExtractFromTemplate = (tplId: string) => {
    setSelectedTplId(tplId);
    const tpl = templates.find((t) => t.id === tplId);
    const extracted = extractLongQuoteStyleFromTemplate(tpl);
    if (extracted) {
      updateStyle(extracted);
      setNotice(isZh ? `已从模板「${tpl?.name}」导入长引用样式。` : `Imported style from ${tpl?.name}.`);
    }
  };

  const handleImportDocx = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    setNotice(null);
    try {
      let bytes: Uint8Array = new Uint8Array(await file.arrayBuffer());
      if (/\.doc$/i.test(file.name) && !isZipHeader(bytes)) {
        const conv = await nativeConvertDocToDocx(bytes, file.name);
        if (!conv.ok || !conv.docxBytes) {
          throw new Error(conv.message || '请先将 .doc 另存为 .docx 后再导入');
        }
        bytes = conv.docxBytes;
      }
      if (!isZipHeader(bytes)) {
        throw new Error('请选择有效的 .docx 文件');
      }
      const extracted = await extractLongQuoteStyleFromDocx(bytes);
      if (!extracted) {
        setNotice(isZh ? '未在该 .docx 中识别到独立长引用样式。' : 'No quote style detected in .docx.');
        return;
      }
      updateStyle(extracted);
      setNotice(isZh ? `已从 ${file.name} 智能提取长引用样式。` : `Extracted quote style from ${file.name}.`);
    } catch (err) {
      setNotice(err instanceof Error ? err.message : String(err));
    }
  };

  const handleExtractFromActiveDoc = async () => {
    if (!activeDocBaseDocxBase64) return;
    setNotice(null);
    try {
      const bin = atob(activeDocBaseDocxBase64);
      const bytes = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
      const extracted = await extractLongQuoteStyleFromDocx(bytes);
      if (!extracted) {
        setNotice(isZh ? '当前文档未检测到独立引文段落样式。' : 'No quote style found in current doc.');
        return;
      }
      updateStyle(extracted);
      setNotice(isZh ? '已从当前文档提取长引用样式。' : 'Extracted quote style from current doc.');
    } catch (err) {
      setNotice(err instanceof Error ? err.message : String(err));
    }
  };

  const s = draft.style;

  return (
    <div className="arc-modal-backdrop" onClick={onClose}>
      <div
        className="arc-modal"
        style={{ maxWidth: 740, width: 'min(95vw, 740px)' }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="arc-modal-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <Quote size={18} color="var(--accent)" />
            <strong>{isZh ? '长引用识别规则与排版样式配置' : 'Long Quote Rules & Style'}</strong>
          </div>
          <button type="button" className="arc-btn" onClick={onClose}>
            <X size={14} />
          </button>
        </div>

        <div
          className="arc-modal-body"
          style={{ display: 'flex', flexDirection: 'column', gap: 12, fontSize: 12 }}
        >
          <input
            ref={fileInputRef}
            type="file"
            accept=".docx,.doc"
            style={{ display: 'none' }}
            onChange={handleImportDocx}
          />

          {/* Detection rules */}
          <div
            style={{
              border: '1px solid var(--border-subtle)',
              borderRadius: 'var(--arc-radius-sm)',
              padding: 10,
              display: 'flex',
              flexDirection: 'column',
              gap: 8,
            }}
          >
            <strong style={{ color: 'var(--text-secondary)' }}>
              {isZh ? '1. 三层智能识别规则' : '1. Detection Rules'}
            </strong>
            <div style={{ display: 'flex', flexWrap: 'wrap', gap: 14 }}>
              <label style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                <input
                  type="checkbox"
                  checked={draft.enabled}
                  onChange={(e) => setDraft({ ...draft, enabled: e.target.checked })}
                />
                <span>{isZh ? '启用长引用处理与导出确认流' : 'Enable Long Quotes'}</span>
              </label>
              <label style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                <input
                  type="checkbox"
                  checked={draft.preferTemplateStyle}
                  onChange={(e) => setDraft({ ...draft, preferTemplateStyle: e.target.checked })}
                />
                <span>{isZh ? '优先使用所选 Word 模板内置引文样式' : 'Prefer Template Quote Style'}</span>
              </label>
              <label style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                <input
                  type="checkbox"
                  checked={draft.detectExplicitSyntax}
                  onChange={(e) => setDraft({ ...draft, detectExplicitSyntax: e.target.checked })}
                />
                <span>{isZh ? '识别显式语法 (Markdown > / LaTeX quote)' : 'Explicit Syntax'}</span>
              </label>
              <label style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                <input
                  type="checkbox"
                  checked={draft.detectDocxQuoteStyle}
                  onChange={(e) => setDraft({ ...draft, detectDocxQuoteStyle: e.target.checked })}
                />
                <span>{isZh ? '识别原 .docx 引文样式与缩进' : 'Original .docx Quote Style'}</span>
              </label>
              <label style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                <input
                  type="checkbox"
                  checked={draft.detectHeuristic}
                  onChange={(e) => setDraft({ ...draft, detectHeuristic: e.target.checked })}
                />
                <span>{isZh ? '启用疑似候选启发式检测' : 'Heuristic Candidate Detection'}</span>
              </label>
              <label style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                <input
                  type="checkbox"
                  disabled={!draft.detectHeuristic}
                  checked={draft.heuristicRequireQuotes}
                  onChange={(e) => setDraft({ ...draft, heuristicRequireQuotes: e.target.checked })}
                />
                <span>{isZh ? '启发式要求引号包裹（关闭则检测长多行段落）' : 'Require Quotes'}</span>
              </label>
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, minmax(0, 1fr))', gap: 8 }}>
              <label>
                <span style={{ color: 'var(--text-muted)' }}>{isZh ? '最少字数阈值' : 'Min Chars'}</span>
                <input
                  type="number"
                  className="arc-input"
                  value={draft.heuristicMinChars}
                  onChange={(e) =>
                    setDraft({ ...draft, heuristicMinChars: Number(e.target.value) || 20 })
                  }
                />
              </label>
              <label>
                <span style={{ color: 'var(--text-muted)' }}>{isZh ? '最少估算行数' : 'Min Lines'}</span>
                <input
                  type="number"
                  className="arc-input"
                  value={draft.heuristicMinLines}
                  onChange={(e) =>
                    setDraft({ ...draft, heuristicMinLines: Number(e.target.value) || 2 })
                  }
                />
              </label>
              <label>
                <span style={{ color: 'var(--text-muted)' }}>{isZh ? '每行估算字数' : 'Chars / Line'}</span>
                <input
                  type="number"
                  className="arc-input"
                  value={draft.estimatedCharsPerLine}
                  onChange={(e) =>
                    setDraft({ ...draft, estimatedCharsPerLine: Number(e.target.value) || 35 })
                  }
                />
              </label>
            </div>
          </div>

          {/* Smart style extraction */}
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8, alignItems: 'center' }}>
            <select
              className="arc-input"
              style={{ width: 'auto', minWidth: 220 }}
              value={selectedTplId}
              onChange={(e) => handleExtractFromTemplate(e.target.value)}
            >
              <option value="">{isZh ? '从已保存 Word 模板导入引文样式…' : 'Import from Word Template…'}</option>
              {wordTemplatesWithQuote.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.name}
                </option>
              ))}
            </select>
            <button type="button" className="arc-btn" onClick={() => fileInputRef.current?.click()}>
              <Upload size={13} />
              <span>{isZh ? '从 .docx 提取长引用样式' : 'Extract from .docx'}</span>
            </button>
            {activeDocBaseDocxBase64 && (
              <button type="button" className="arc-btn" onClick={handleExtractFromActiveDoc}>
                <Sparkles size={13} />
                <span>{isZh ? '从当前文档提取' : 'From Current Doc'}</span>
              </button>
            )}
          </div>

          {notice && (
            <div
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: 8,
                padding: '6px 10px',
                borderRadius: 'var(--arc-radius-sm)',
                background: 'var(--accent-soft)',
              }}
            >
              <AlertCircle size={14} color="var(--accent)" />
              <span style={{ flex: 1 }}>{notice}</span>
            </div>
          )}

          {/* Style parameters */}
          <div
            style={{
              border: '1px solid var(--border-subtle)',
              borderRadius: 'var(--arc-radius-sm)',
              padding: 10,
              display: 'flex',
              flexDirection: 'column',
              gap: 8,
            }}
          >
            <strong style={{ color: 'var(--text-secondary)' }}>
              {isZh ? '2. 默认长引用 Word 样式 (ArcLongQuote)' : '2. Default Long Quote Style'}
            </strong>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4, minmax(0, 1fr))', gap: 6 }}>
              <label>
                <span style={{ color: 'var(--text-muted)' }}>{isZh ? '中文字体' : 'CN Font'}</span>
                <input
                  type="text"
                  className="arc-input"
                  value={s.fontEastAsia ?? ''}
                  onChange={(e) => updateStyle({ fontEastAsia: e.target.value || undefined })}
                />
              </label>
              <label>
                <span style={{ color: 'var(--text-muted)' }}>{isZh ? '西文字体' : 'EN Font'}</span>
                <input
                  type="text"
                  className="arc-input"
                  value={s.fontAscii ?? ''}
                  onChange={(e) => updateStyle({ fontAscii: e.target.value || undefined })}
                />
              </label>
              <label>
                <span style={{ color: 'var(--text-muted)' }}>{isZh ? '字号 (pt)' : 'Size (pt)'}</span>
                <input
                  type="number"
                  step="0.5"
                  className="arc-input"
                  value={s.fontSizeHalfPt ? s.fontSizeHalfPt / 2 : ''}
                  onChange={(e) => {
                    const pt = Number(e.target.value);
                    updateStyle({
                      fontSizeHalfPt: Number.isFinite(pt) && pt > 0 ? Math.round(pt * 2) : undefined,
                    });
                  }}
                />
              </label>
              <label>
                <span style={{ color: 'var(--text-muted)' }}>{isZh ? '对齐' : 'Align'}</span>
                <select
                  className="arc-input"
                  value={s.alignment ?? 'both'}
                  onChange={(e) =>
                    updateStyle({ alignment: e.target.value as LongQuoteStyleSpec['alignment'] })
                  }
                >
                  <option value="left">{isZh ? '左对齐' : 'Left'}</option>
                  <option value="both">{isZh ? '两端对齐' : 'Justify'}</option>
                  <option value="center">{isZh ? '居中' : 'Center'}</option>
                  <option value="right">{isZh ? '右对齐' : 'Right'}</option>
                </select>
              </label>
              <label>
                <span style={{ color: 'var(--text-muted)' }}>{isZh ? '左缩进 (twips)' : 'Left Indent'}</span>
                <input
                  type="number"
                  className="arc-input"
                  value={s.leftIndentTwips ?? 0}
                  onChange={(e) => updateStyle({ leftIndentTwips: Number(e.target.value) || 0 })}
                />
              </label>
              <label>
                <span style={{ color: 'var(--text-muted)' }}>{isZh ? '右缩进 (twips)' : 'Right Indent'}</span>
                <input
                  type="number"
                  className="arc-input"
                  value={s.rightIndentTwips ?? 0}
                  onChange={(e) => updateStyle({ rightIndentTwips: Number(e.target.value) || 0 })}
                />
              </label>
              <label>
                <span style={{ color: 'var(--text-muted)' }}>{isZh ? '段前/后 (twips)' : 'Space Before'}</span>
                <input
                  type="number"
                  className="arc-input"
                  value={s.spaceBeforeTwips ?? 0}
                  onChange={(e) => {
                    const v = Number(e.target.value) || 0;
                    updateStyle({ spaceBeforeTwips: v, spaceAfterTwips: v });
                  }}
                />
              </label>
              <label>
                <span style={{ color: 'var(--text-muted)' }}>{isZh ? '行距 (240=单倍)' : 'Line Spacing'}</span>
                <input
                  type="number"
                  className="arc-input"
                  value={s.lineSpacing ?? 276}
                  onChange={(e) => updateStyle({ lineSpacing: Number(e.target.value) || 240 })}
                />
              </label>
              <label>
                <span style={{ color: 'var(--text-muted)' }}>{isZh ? '文字颜色 HEX' : 'Text Color'}</span>
                <input
                  type="text"
                  className="arc-input"
                  value={s.colorHex ?? ''}
                  onChange={(e) => updateStyle({ colorHex: e.target.value || undefined })}
                />
              </label>
              <label>
                <span style={{ color: 'var(--text-muted)' }}>{isZh ? '左边框颜色 HEX' : 'Left Border'}</span>
                <input
                  type="text"
                  className="arc-input"
                  value={s.leftBorderColorHex ?? ''}
                  onChange={(e) => updateStyle({ leftBorderColorHex: e.target.value || undefined })}
                />
              </label>
              <label>
                <span style={{ color: 'var(--text-muted)' }}>{isZh ? '左边框粗细(1/8pt)' : 'Border Sz'}</span>
                <input
                  type="number"
                  className="arc-input"
                  value={s.leftBorderSizeEighthPt ?? 0}
                  onChange={(e) =>
                    updateStyle({ leftBorderSizeEighthPt: Number(e.target.value) || 0 })
                  }
                />
              </label>
              <label>
                <span style={{ color: 'var(--text-muted)' }}>{isZh ? '底纹填充 HEX' : 'Shading Fill'}</span>
                <input
                  type="text"
                  className="arc-input"
                  value={s.shadingFillHex ?? ''}
                  onChange={(e) => updateStyle({ shadingFillHex: e.target.value || undefined })}
                  placeholder={isZh ? '可选如 F8FAFC' : 'Optional'}
                />
              </label>
            </div>
            <div style={{ display: 'flex', gap: 14 }}>
              <label style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                <input
                  type="checkbox"
                  checked={Boolean(s.italic)}
                  onChange={(e) => updateStyle({ italic: e.target.checked })}
                />
                <span>{isZh ? '斜体' : 'Italic'}</span>
              </label>
              <label style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                <input
                  type="checkbox"
                  checked={Boolean(s.bold)}
                  onChange={(e) => updateStyle({ bold: e.target.checked })}
                />
                <span>{isZh ? '加粗' : 'Bold'}</span>
              </label>
            </div>

            {/* Live quote preview */}
            <div
              style={{
                padding: '10px 14px',
                borderRadius: 'var(--arc-radius-sm)',
                background: s.shadingFillHex ? `#${s.shadingFillHex.replace(/^#/, '')}` : 'var(--bg-subtle)',
                borderLeft:
                  s.leftBorderColorHex && (s.leftBorderSizeEighthPt ?? 0) > 0
                    ? `${Math.max(2, Math.round((s.leftBorderSizeEighthPt ?? 12) / 4))}px solid #${s.leftBorderColorHex.replace(/^#/, '')}`
                    : 'none',
                marginLeft: Math.min(48, Math.round((s.leftIndentTwips ?? 0) / 20)),
                marginRight: Math.min(36, Math.round((s.rightIndentTwips ?? 0) / 20)),
                color: s.colorHex ? `#${s.colorHex.replace(/^#/, '')}` : 'var(--text-primary)',
                fontStyle: s.italic ? 'italic' : 'normal',
                fontWeight: s.bold ? 700 : 400,
                fontSize: s.fontSizeHalfPt ? Math.max(11, Math.round(s.fontSizeHalfPt / 2)) : 12,
                lineHeight: s.lineSpacing ? s.lineSpacing / 240 : 1.35,
              }}
            >
              “在学术论文写作中，超过三行的整段原话引述通常采用独立缩进的块级长引用排版，以清晰区分作者论述与被引用文献原文。”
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
            onClick={() => {
              onSave(draft);
              onClose();
            }}
          >
            <Check size={14} />
            <span>{isZh ? '保存长引用配置' : 'Save Long Quote Config'}</span>
          </button>
        </div>
      </div>
    </div>
  );
};
