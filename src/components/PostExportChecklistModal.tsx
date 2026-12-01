import React, { useState } from 'react';
import { Check, ClipboardCheck, SkipForward, X } from 'lucide-react';

interface PostExportChecklistModalProps {
  isZh?: boolean;
  filename?: string;
  savedPath?: string;
  onClose: () => void;
}

const CHECKLIST_ITEMS: Array<{ id: number; zh: string; en: string }> = [
  {
    id: 1,
    zh: '检查长引用',
    en: 'Check long quotations',
  },
  {
    id: 2,
    zh: '检查参考文献',
    en: 'Check references / bibliography',
  },
  {
    id: 3,
    zh: '检查单双引号是否与手动打出来的一致',
    en: 'Check whether single and double quotation marks match manually typed ones',
  },
  {
    id: 4,
    zh: '检查全文中所有的书籍名或其他需要斜体（或书名号）的字段是否显示为斜体（或书名号）',
    en: 'Check whether all book titles or other fields requiring italics (or Chinese title marks) throughout the document are formatted properly',
  },
  {
    id: 5,
    zh: '如果有表格或图片的也要检查一下',
    en: 'Check tables and figures/images if present',
  },
  {
    id: 6,
    zh: '从头到尾再检查一遍，然后手动更新目录',
    en: 'Review the entire document from start to finish, then manually update the Table of Contents',
  },
];

export const PostExportChecklistModal: React.FC<PostExportChecklistModalProps> = ({
  isZh = true,
  filename,
  savedPath,
  onClose,
}) => {
  const [checked, setChecked] = useState<Record<number, boolean>>({});

  const toggleItem = (id: number) => {
    setChecked((prev) => ({ ...prev, [id]: !prev[id] }));
  };

  const checkedCount = CHECKLIST_ITEMS.filter((item) => checked[item.id]).length;
  const allChecked = checkedCount === CHECKLIST_ITEMS.length;

  return (
    <div className="arc-modal-backdrop" style={{ zIndex: 1100 }}>
      <div
        className="arc-modal"
        style={{ width: 'min(94vw, 540px)' }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="arc-modal-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <ClipboardCheck size={17} style={{ color: 'var(--accent)' }} />
            <span style={{ fontWeight: 700, fontSize: 15 }}>
              {isZh ? '导出完成 · 校对清单' : 'Export Complete · Proofreading Checklist'}
            </span>
          </div>
          <button
            type="button"
            className="arc-btn arc-btn-ghost"
            onClick={onClose}
            aria-label={isZh ? '关闭' : 'Close'}
            style={{ width: 28, height: 28, padding: 0 }}
          >
            <X size={15} />
          </button>
        </div>

        <div className="arc-modal-body" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
          {(filename || savedPath) && (
            <div
              style={{
                padding: '7px 10px',
                borderRadius: 8,
                background: 'var(--bg-subtle)',
                border: '1px solid var(--border-subtle)',
                fontSize: 12,
                color: 'var(--text-secondary)',
                wordBreak: 'break-all',
              }}
            >
              {isZh ? '已导出文件：' : 'Exported file: '}
              <strong style={{ color: 'var(--text-primary)' }}>{savedPath ?? filename}</strong>
            </div>
          )}

          <div
            style={{
              fontSize: 13,
              fontWeight: 600,
              color: 'var(--text-primary)',
              lineHeight: 1.5,
            }}
          >
            {isZh
              ? '由于软件限制，在导出后请您务必再次校对/修改以下内容：'
              : 'Due to software limitations, please carefully proofread / modify the following items after export:'}
          </div>

          <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
            {CHECKLIST_ITEMS.map((item) => {
              const isChecked = Boolean(checked[item.id]);
              return (
                <label
                  key={item.id}
                  style={{
                    display: 'flex',
                    alignItems: 'flex-start',
                    gap: 10,
                    padding: '10px 12px',
                    borderRadius: 10,
                    border: `1px solid ${isChecked ? 'var(--accent)' : 'var(--border-subtle)'}`,
                    background: isChecked
                      ? 'color-mix(in srgb, var(--accent) 10%, var(--bg-surface))'
                      : 'var(--bg-subtle)',
                    cursor: 'pointer',
                    userSelect: 'none',
                    transition: 'border-color 0.15s ease, background 0.15s ease',
                  }}
                >
                  <input
                    type="checkbox"
                    checked={isChecked}
                    onChange={() => toggleItem(item.id)}
                    style={{
                      marginTop: 3,
                      width: 16,
                      height: 16,
                      accentColor: 'var(--accent)',
                      flexShrink: 0,
                      cursor: 'pointer',
                    }}
                  />
                  <span
                    style={{
                      fontSize: 13,
                      lineHeight: 1.55,
                      color: isChecked ? 'var(--text-muted)' : 'var(--text-primary)',
                      textDecoration: isChecked ? 'line-through' : 'none',
                    }}
                  >
                    {item.id}. {isZh ? item.zh : item.en}
                  </span>
                </label>
              );
            })}
          </div>

          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              gap: 8,
              fontSize: 12,
              color: 'var(--text-muted)',
              paddingTop: 2,
            }}
          >
            <span>
              {isZh
                ? '每项核对完后您可以在序号前打勾备忘，也可以直接跳过'
                : 'Check off each item above as you verify it, or skip directly.'}
            </span>
            <span style={{ fontWeight: 600, color: 'var(--accent)', flexShrink: 0 }}>
              {isZh
                ? `已核对 ${checkedCount} / ${CHECKLIST_ITEMS.length} 项`
                : `${checkedCount} / ${CHECKLIST_ITEMS.length} checked`}
            </span>
          </div>
        </div>

        <div
          className="arc-modal-footer"
          style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}
        >
          <button type="button" className="arc-btn arc-btn-ghost" onClick={onClose}>
            <SkipForward size={14} />
            <span>{isZh ? '跳过' : 'Skip'}</span>
          </button>
          <button type="button" className="arc-btn arc-btn-primary" onClick={onClose}>
            <Check size={14} />
            <span>
              {allChecked
                ? isZh
                  ? '全部核对完成'
                  : 'All Checked · Close'
                : isZh
                  ? '完成'
                  : 'Done'}
            </span>
          </button>
        </div>
      </div>
    </div>
  );
};
