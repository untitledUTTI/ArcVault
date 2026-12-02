import React, { useState } from 'react';
import { X } from 'lucide-react';
import {
  QUICK_FORMAT_CATEGORIES,
  type QuickFormatCategoryId,
  type QuickFormatCommandId,
  type QuickFormatOptions,
} from '../core/quickFormat';
import type { EditorFormat } from '../types/archive';

interface DesktopCapsuleFormatPopoverProps {
  isZh: boolean;
  activeFormat: EditorFormat;
  placement: 'top' | 'bottom';
  popoverRef?: React.Ref<HTMLDivElement>;
  leftOffset?: number;
  maxHeight?: number;
  onApplyFormat: (commandId: QuickFormatCommandId, options?: QuickFormatOptions) => void;
  onClose: () => void;
  onMouseEnter?: () => void;
  onMouseLeave?: () => void;
}

const TABLE_GRID_ROWS = 6;
const TABLE_GRID_COLS = 6;

export const DesktopCapsuleFormatPopover: React.FC<DesktopCapsuleFormatPopoverProps> = ({
  isZh,
  activeFormat,
  placement,
  popoverRef,
  leftOffset,
  maxHeight,
  onApplyFormat,
  onClose,
  onMouseEnter,
  onMouseLeave,
}) => {
  const [activeTab, setActiveTab] = useState<QuickFormatCategoryId>('format');
  const [tableHover, setTableHover] = useState<{ rows: number; cols: number }>({
    rows: 3,
    cols: 3,
  });

  const activeCategory =
    QUICK_FORMAT_CATEGORIES.find((c) => c.id === activeTab) ??
    QUICK_FORMAT_CATEGORIES[0];

  return (
    <div
      ref={popoverRef}
      className={`arc-capsule-format-popover is-${placement}`}
      style={{
        ...(leftOffset !== undefined ? { left: leftOffset } : {}),
        ...(maxHeight !== undefined ? { maxHeight } : {}),
      }}
      role="dialog"
      aria-label={isZh ? '快捷格式菜单' : 'Quick Format Menu'}
      onMouseDown={(e) => e.preventDefault()}
      onClick={(e) => e.stopPropagation()}
      onMouseEnter={onMouseEnter}
      onMouseLeave={onMouseLeave}
    >
      <div className="arc-capsule-format-header">
        <div className="arc-capsule-format-tabs" role="tablist">
          {QUICK_FORMAT_CATEGORIES.map((cat) => {
            const selected = cat.id === activeTab;
            return (
              <button
                key={cat.id}
                type="button"
                role="tab"
                aria-selected={selected}
                className={`arc-capsule-format-tab ${selected ? 'is-active' : ''}`}
                onClick={() => setActiveTab(cat.id)}
              >
                {isZh ? cat.labelZh : cat.labelEn}
              </button>
            );
          })}
        </div>
        <span className="arc-quick-popover-mode">
          {activeFormat === 'latex' ? 'LaTeX' : 'MD'}
        </span>
        <button
          type="button"
          className="arc-quick-popover-close"
          aria-label={isZh ? '关闭格式菜单' : 'Close format menu'}
          onClick={onClose}
        >
          <X size={13} />
        </button>
      </div>

      {activeCategory.id === 'tableMath' && (
        <div className="arc-quick-table-picker">
          <div className="arc-quick-table-picker-label">
            {isZh
              ? `插入 ${tableHover.rows} × ${tableHover.cols} 表格`
              : `Insert ${tableHover.rows} × ${tableHover.cols} Table`}
          </div>
          <div
            className="arc-quick-table-grid"
            style={{ gridTemplateColumns: `repeat(${TABLE_GRID_COLS}, 1fr)` }}
            onMouseLeave={() => setTableHover({ rows: 3, cols: 3 })}
          >
            {Array.from({ length: TABLE_GRID_ROWS * TABLE_GRID_COLS }, (_, idx) => {
              const r = Math.floor(idx / TABLE_GRID_COLS) + 1;
              const c = (idx % TABLE_GRID_COLS) + 1;
              const active = r <= tableHover.rows && c <= tableHover.cols;
              return (
                <button
                  key={`${r}-${c}`}
                  type="button"
                  className={`arc-quick-table-cell ${active ? 'is-selected' : ''}`}
                  aria-label={`${r} x ${c}`}
                  onMouseEnter={() => setTableHover({ rows: r, cols: c })}
                  onFocus={() => setTableHover({ rows: r, cols: c })}
                  onClick={() => onApplyFormat('tableGrid', { rows: r, cols: c })}
                />
              );
            })}
          </div>
        </div>
      )}

      <div className="arc-quick-popover-grid">
        {activeCategory.actions.map((action) => (
          <button
            key={action.id}
            type="button"
            className="arc-quick-popover-action"
            onClick={() => onApplyFormat(action.id)}
          >
            {action.shortTag && (
              <span className="arc-quick-popover-tag">{action.shortTag}</span>
            )}
            <span className="arc-quick-popover-label">
              {isZh ? action.labelZh : action.labelEn}
            </span>
          </button>
        ))}
      </div>
    </div>
  );
};
