import type { EditorFormat } from '../types/archive';

export type QuickFormatCategoryId =
  | 'format'
  | 'heading'
  | 'list'
  | 'block'
  | 'tableMath'
  | 'insert';

export type QuickFormatCommandId =
  | 'bold'
  | 'italic'
  | 'strike'
  | 'highlight'
  | 'inlineCode'
  | 'clearFormat'
  | 'h1'
  | 'h2'
  | 'h3'
  | 'h4'
  | 'h5'
  | 'h6'
  | 'bulletList'
  | 'orderedList'
  | 'taskList'
  | 'indent'
  | 'outdent'
  | 'blockquote'
  | 'callout'
  | 'codeBlock'
  | 'hr'
  | 'tableGrid'
  | 'inlineMath'
  | 'blockMath'
  | 'numberedEq'
  | 'link'
  | 'image'
  | 'footnote'
  | 'comment';

export interface QuickFormatOptions {
  rows?: number;
  cols?: number;
}

export interface QuickFormatEditResult {
  text: string;
  selectionStart: number;
  selectionEnd: number;
}

export interface QuickFormatActionMeta {
  id: QuickFormatCommandId;
  labelZh: string;
  labelEn: string;
  shortTag?: string;
}

export interface QuickFormatCategoryMeta {
  id: QuickFormatCategoryId;
  labelZh: string;
  labelEn: string;
  actions: QuickFormatActionMeta[];
}

export const QUICK_FORMAT_CATEGORIES: QuickFormatCategoryMeta[] = [
  {
    id: 'format',
    labelZh: '格式',
    labelEn: 'Format',
    actions: [
      { id: 'bold', labelZh: '粗体', labelEn: 'Bold', shortTag: 'B' },
      { id: 'italic', labelZh: '斜体', labelEn: 'Italic', shortTag: 'I' },
      { id: 'strike', labelZh: '删除线', labelEn: 'Strikethrough', shortTag: 'S' },
      { id: 'highlight', labelZh: '高亮', labelEn: 'Highlight', shortTag: '==' },
      { id: 'inlineCode', labelZh: '行内代码', labelEn: 'Inline Code', shortTag: '</>' },
      { id: 'clearFormat', labelZh: '清除格式', labelEn: 'Clear', shortTag: 'Tx' },
    ],
  },
  {
    id: 'heading',
    labelZh: '标题',
    labelEn: 'Heading',
    actions: [
      { id: 'h1', labelZh: '一级标题', labelEn: 'Heading 1', shortTag: 'H1' },
      { id: 'h2', labelZh: '二级标题', labelEn: 'Heading 2', shortTag: 'H2' },
      { id: 'h3', labelZh: '三级标题', labelEn: 'Heading 3', shortTag: 'H3' },
      { id: 'h4', labelZh: '四级标题', labelEn: 'Heading 4', shortTag: 'H4' },
      { id: 'h5', labelZh: '五级标题', labelEn: 'Heading 5', shortTag: 'H5' },
      { id: 'h6', labelZh: '六级标题', labelEn: 'Heading 6', shortTag: 'H6' },
    ],
  },
  {
    id: 'list',
    labelZh: '列表',
    labelEn: 'List',
    actions: [
      { id: 'bulletList', labelZh: '无序列表', labelEn: 'Bulleted List', shortTag: '•' },
      { id: 'orderedList', labelZh: '有序列表', labelEn: 'Numbered List', shortTag: '1.' },
      { id: 'taskList', labelZh: '任务列表', labelEn: 'Task List', shortTag: '☑' },
      { id: 'indent', labelZh: '增加缩进', labelEn: 'Indent', shortTag: '→|' },
      { id: 'outdent', labelZh: '减少缩进', labelEn: 'Outdent', shortTag: '|←' },
    ],
  },
  {
    id: 'block',
    labelZh: '块级',
    labelEn: 'Block',
    actions: [
      { id: 'blockquote', labelZh: '引用块', labelEn: 'Quote', shortTag: '>' },
      { id: 'callout', labelZh: 'Callout', labelEn: 'Callout', shortTag: '[!]' },
      { id: 'codeBlock', labelZh: '代码块', labelEn: 'Code Block', shortTag: '```' },
      { id: 'hr', labelZh: '分割线', labelEn: 'Divider', shortTag: '—' },
    ],
  },
  {
    id: 'tableMath',
    labelZh: '表/公式',
    labelEn: 'Table/Math',
    actions: [
      { id: 'inlineMath', labelZh: '行内公式', labelEn: 'Inline Math', shortTag: '$' },
      { id: 'blockMath', labelZh: '块级公式', labelEn: 'Block Math', shortTag: '$$' },
      { id: 'numberedEq', labelZh: '编号公式', labelEn: 'Numbered Eq', shortTag: '(1)' },
    ],
  },
  {
    id: 'insert',
    labelZh: '其他',
    labelEn: 'Other',
    actions: [
      { id: 'link', labelZh: '超链接', labelEn: 'Link', shortTag: '[]' },
      { id: 'image', labelZh: '图片', labelEn: 'Image', shortTag: '![]' },
      { id: 'footnote', labelZh: '脚注', labelEn: 'Footnote', shortTag: '[^]' },
      { id: 'comment', labelZh: '注释', labelEn: 'Comment', shortTag: '%%' },
    ],
  },
];

function clampRange(len: number, start: number, end: number): [number, number] {
  const s = Math.max(0, Math.min(len, start));
  const e = Math.max(s, Math.min(len, end));
  return [s, e];
}

function applyInlineWrap(
  text: string,
  from: number,
  to: number,
  prefix: string,
  suffix: string,
): QuickFormatEditResult {
  const selected = text.slice(from, to);
  if (from === to) {
    // Check if cursor is already inside empty pair e.g. **|**
    if (
      from >= prefix.length &&
      text.slice(from - prefix.length, from) === prefix &&
      text.slice(from, from + suffix.length) === suffix
    ) {
      const next = text.slice(0, from - prefix.length) + text.slice(from + suffix.length);
      const caret = from - prefix.length;
      return { text: next, selectionStart: caret, selectionEnd: caret };
    }
    const next = text.slice(0, from) + prefix + suffix + text.slice(to);
    const caret = from + prefix.length;
    return { text: next, selectionStart: caret, selectionEnd: caret };
  }

  // Unwrap if selection itself is wrapped
  if (
    selected.length >= prefix.length + suffix.length &&
    selected.startsWith(prefix) &&
    selected.endsWith(suffix)
  ) {
    const inner = selected.slice(prefix.length, selected.length - suffix.length);
    const next = text.slice(0, from) + inner + text.slice(to);
    return { text: next, selectionStart: from, selectionEnd: from + inner.length };
  }

  // Unwrap if surrounding text matches prefix/suffix
  if (
    from >= prefix.length &&
    text.slice(from - prefix.length, from) === prefix &&
    text.slice(to, to + suffix.length) === suffix
  ) {
    const next =
      text.slice(0, from - prefix.length) + selected + text.slice(to + suffix.length);
    const start = from - prefix.length;
    return { text: next, selectionStart: start, selectionEnd: start + selected.length };
  }

  const next = text.slice(0, from) + prefix + selected + suffix + text.slice(to);
  return {
    text: next,
    selectionStart: from + prefix.length,
    selectionEnd: from + prefix.length + selected.length,
  };
}

function getLineSpan(text: string, from: number, to: number): { lineStart: number; lineEnd: number } {
  const lineStart = text.lastIndexOf('\n', Math.max(0, from - 1)) + 1;
  const searchFrom = to > from && text[to - 1] === '\n' ? to - 1 : to;
  const nlAfter = text.indexOf('\n', searchFrom);
  const lineEnd = nlAfter === -1 ? text.length : nlAfter;
  return { lineStart, lineEnd };
}

function applyLineTransform(
  text: string,
  from: number,
  to: number,
  transform: (lines: string[]) => string[],
): QuickFormatEditResult {
  const { lineStart, lineEnd } = getLineSpan(text, from, to);
  const block = text.slice(lineStart, lineEnd);
  const lines = block.split('\n');
  const nextLines = transform(lines);
  const replacement = nextLines.join('\n');
  const nextText = text.slice(0, lineStart) + replacement + text.slice(lineEnd);
  const delta = replacement.length - block.length;
  if (from === to) {
    const caret = Math.max(lineStart, Math.min(lineStart + replacement.length, from + delta));
    return { text: nextText, selectionStart: caret, selectionEnd: caret };
  }
  return {
    text: nextText,
    selectionStart: lineStart,
    selectionEnd: lineStart + replacement.length,
  };
}

function buildMarkdownTable(rows: number, cols: number): { snippet: string; caretOffset: number } {
  const r = Math.max(2, Math.min(8, rows));
  const c = Math.max(1, Math.min(8, cols));
  const headerCells = Array.from({ length: c }, (_, i) => ` 列${i + 1} `);
  const sepCells = Array.from({ length: c }, () => ' --- ');
  const header = `|${headerCells.join('|')}|`;
  const sep = `|${sepCells.join('|')}|`;
  const bodyRows = Array.from({ length: r - 1 }, () => `|${Array.from({ length: c }, () => '   ').join('|')}|`);
  const snippet = `${header}\n${sep}\n${bodyRows.join('\n')}`;
  return { snippet, caretOffset: 2 };
}

function buildLatexTable(rows: number, cols: number): { snippet: string; caretOffset: number } {
  const r = Math.max(2, Math.min(8, rows));
  const c = Math.max(1, Math.min(8, cols));
  const align = 'l'.repeat(c);
  const header = `${Array.from({ length: c }, (_, i) => `Col ${i + 1}`).join(' & ')} \\\\`;
  const rowLine = `${Array.from({ length: c }, () => ' ').join(' & ')} \\\\`;
  const body = Array.from({ length: r - 1 }, () => rowLine).join('\n');
  const prefix = `\\begin{tabular}{${align}}\n\\hline\n`;
  const snippet = `${prefix}${header}\n\\hline\n${body}\n\\hline\n\\end{tabular}`;
  return { snippet, caretOffset: prefix.length };
}

function insertBlockSnippet(
  text: string,
  from: number,
  to: number,
  snippet: string,
  caretOffsetInSnippet: number,
): QuickFormatEditResult {
  const needsLeadingNewline = from > 0 && text[from - 1] !== '\n';
  const lead = needsLeadingNewline ? '\n' : '';
  const needsTrailingNewline = to < text.length && text[to] !== '\n';
  const trail = needsTrailingNewline ? '\n' : '';
  const inserted = `${lead}${snippet}${trail}`;
  const nextText = text.slice(0, from) + inserted + text.slice(to);
  const caret = from + lead.length + caretOffsetInSnippet;
  return { text: nextText, selectionStart: caret, selectionEnd: caret };
}

export function applyQuickFormatEdit(
  text: string,
  rawStart: number,
  rawEnd: number,
  commandId: QuickFormatCommandId,
  format: EditorFormat,
  options?: QuickFormatOptions,
): QuickFormatEditResult {
  const [from, to] = clampRange(text.length, rawStart, rawEnd);
  const isLatex = format === 'latex';

  switch (commandId) {
    case 'bold':
      return isLatex
        ? applyInlineWrap(text, from, to, '\\textbf{', '}')
        : applyInlineWrap(text, from, to, '**', '**');

    case 'italic':
      return isLatex
        ? applyInlineWrap(text, from, to, '\\textit{', '}')
        : applyInlineWrap(text, from, to, '*', '*');

    case 'strike':
      return isLatex
        ? applyInlineWrap(text, from, to, '\\sout{', '}')
        : applyInlineWrap(text, from, to, '~~', '~~');

    case 'highlight':
      return isLatex
        ? applyInlineWrap(text, from, to, '\\hl{', '}')
        : applyInlineWrap(text, from, to, '==', '==');

    case 'inlineCode':
      return isLatex
        ? applyInlineWrap(text, from, to, '\\texttt{', '}')
        : applyInlineWrap(text, from, to, '`', '`');

    case 'clearFormat': {
      const strip = (s: string) =>
        s
          .replace(/\\(?:textbf|textit|sout|hl|texttt)\{([^}]*)\}/g, '$1')
          .replace(/(\*\*|~~|==|`|\*)(.+?)\1/g, '$2')
          .replace(/^#{1,6}\s+/gm, '')
          .replace(/^>\s?/gm, '');
      if (from !== to) {
        const cleaned = strip(text.slice(from, to));
        const nextText = text.slice(0, from) + cleaned + text.slice(to);
        return { text: nextText, selectionStart: from, selectionEnd: from + cleaned.length };
      }
      return applyLineTransform(text, from, to, (lines) => lines.map(strip));
    }

    case 'h1':
    case 'h2':
    case 'h3':
    case 'h4':
    case 'h5':
    case 'h6': {
      const level = Number(commandId.slice(1));
      if (isLatex) {
        const latexCmds = [
          '\\part{',
          '\\section{',
          '\\subsection{',
          '\\subsubsection{',
          '\\paragraph{',
          '\\subparagraph{',
        ];
        const cmd = latexCmds[level - 1] ?? '\\section{';
        if (from !== to) {
          return applyInlineWrap(text, from, to, cmd, '}');
        }
        return applyLineTransform(text, from, to, (lines) =>
          lines.map((line) => {
            const stripped = line
              .replace(/^\\(?:part|chapter|section|subsection|subsubsection|paragraph|subparagraph)\{([^}]*)\}$/, '$1')
              .trim();
            return `${cmd}${stripped}}`;
          }),
        );
      }
      const prefix = `${'#'.repeat(level)} `;
      return applyLineTransform(text, from, to, (lines) => {
        const allHaveSame = lines.every((l) => l.startsWith(prefix));
        return lines.map((l) => {
          const clean = l.replace(/^#{1,6}\s+/, '');
          return allHaveSame ? clean : `${prefix}${clean}`;
        });
      });
    }

    case 'bulletList':
      if (isLatex) {
        const body = from !== to ? text.slice(from, to) : '';
        const snippet = `\\begin{itemize}\n  \\item ${body}\n\\end{itemize}`;
        return insertBlockSnippet(text, from, to, snippet, '\\begin{itemize}\n  \\item '.length);
      }
      return applyLineTransform(text, from, to, (lines) => {
        const allBullet = lines.every((l) => /^\s*-\s+/.test(l) && !/^\s*-\s+\[[ xX]\]\s+/.test(l));
        return lines.map((l) =>
          allBullet ? l.replace(/^(\s*)-\s+/, '$1') : `- ${l.replace(/^(\s*)(?:[-*+]|\d+\.)\s+(?:\[[ xX]\]\s+)?/, '$1')}`,
        );
      });

    case 'orderedList':
      if (isLatex) {
        const body = from !== to ? text.slice(from, to) : '';
        const snippet = `\\begin{enumerate}\n  \\item ${body}\n\\end{enumerate}`;
        return insertBlockSnippet(text, from, to, snippet, '\\begin{enumerate}\n  \\item '.length);
      }
      return applyLineTransform(text, from, to, (lines) => {
        const allOrdered = lines.every((l) => /^\s*\d+\.\s+/.test(l));
        return lines.map((l, idx) =>
          allOrdered
            ? l.replace(/^(\s*)\d+\.\s+/, '$1')
            : `${idx + 1}. ${l.replace(/^(\s*)(?:[-*+]|\d+\.)\s+(?:\[[ xX]\]\s+)?/, '$1')}`,
        );
      });

    case 'taskList':
      if (isLatex) {
        return applyLineTransform(text, from, to, (lines) =>
          lines.map((l) => (l.startsWith('\\item[$\\square$] ') ? l : `\\item[$\\square$] ${l}`)),
        );
      }
      return applyLineTransform(text, from, to, (lines) => {
        const allTask = lines.every((l) => /^\s*-\s+\[[ xX]\]\s+/.test(l));
        return lines.map((l) =>
          allTask
            ? l.replace(/^(\s*)-\s+\[[ xX]\]\s+/, '$1')
            : `- [ ] ${l.replace(/^(\s*)(?:[-*+]|\d+\.)\s+(?:\[[ xX]\]\s+)?/, '$1')}`,
        );
      });

    case 'indent':
      return applyLineTransform(text, from, to, (lines) => lines.map((l) => `  ${l}`));

    case 'outdent':
      return applyLineTransform(text, from, to, (lines) =>
        lines.map((l) => l.replace(/^(?: {1,2}|\t)/, '')),
      );

    case 'blockquote':
      if (isLatex) {
        const body = from !== to ? text.slice(from, to) : '';
        const snippet = `\\begin{quote}\n${body}\n\\end{quote}`;
        return insertBlockSnippet(text, from, to, snippet, '\\begin{quote}\n'.length);
      }
      return applyLineTransform(text, from, to, (lines) => {
        const allQuoted = lines.every((l) => l.startsWith('> '));
        return lines.map((l) => (allQuoted ? l.slice(2) : `> ${l}`));
      });

    case 'callout': {
      if (isLatex) {
        const body = from !== to ? text.slice(from, to) : '';
        const snippet = `\\begin{tcolorbox}[title=Note]\n${body}\n\\end{tcolorbox}`;
        return insertBlockSnippet(text, from, to, snippet, '\\begin{tcolorbox}[title=Note]\n'.length);
      }
      const body = from !== to ? text.slice(from, to).replace(/\n/g, '\n> ') : '';
      const snippet = `> [!note]\n> ${body}`;
      return insertBlockSnippet(text, from, to, snippet, '> [!note]\n> '.length);
    }

    case 'codeBlock': {
      const body = from !== to ? text.slice(from, to) : '';
      if (isLatex) {
        const snippet = `\\begin{verbatim}\n${body}\n\\end{verbatim}`;
        return insertBlockSnippet(text, from, to, snippet, '\\begin{verbatim}\n'.length);
      }
      const snippet = `\`\`\`\n${body}\n\`\`\``;
      return insertBlockSnippet(text, from, to, snippet, 4);
    }

    case 'hr': {
      const snippet = isLatex ? '\\hrulefill' : '---';
      return insertBlockSnippet(text, from, to, snippet, snippet.length);
    }

    case 'tableGrid': {
      const rows = options?.rows ?? 3;
      const cols = options?.cols ?? 3;
      const { snippet, caretOffset } = isLatex
        ? buildLatexTable(rows, cols)
        : buildMarkdownTable(rows, cols);
      return insertBlockSnippet(text, from, to, snippet, caretOffset);
    }

    case 'inlineMath':
      return applyInlineWrap(text, from, to, '$', '$');

    case 'blockMath':
      return applyInlineWrap(text, from, to, '$$\n', '\n$$');

    case 'numberedEq': {
      if (isLatex) {
        const body = from !== to ? text.slice(from, to) : '';
        const snippet = `\\begin{equation}\n${body}\n\\end{equation}`;
        return insertBlockSnippet(text, from, to, snippet, '\\begin{equation}\n'.length);
      }
      const body = from !== to ? text.slice(from, to) : '';
      const snippet = `$$\n${body}\n$$ {#eq:1}`;
      return insertBlockSnippet(text, from, to, snippet, 3);
    }

    case 'link': {
      const selected = text.slice(from, to);
      if (isLatex) {
        const label = selected || '文本';
        const snippet = `\\href{https://}{${label}}`;
        const nextText = text.slice(0, from) + snippet + text.slice(to);
        const caret = from + '\\href{'.length;
        return { text: nextText, selectionStart: caret, selectionEnd: caret + 'https://'.length };
      }
      if (selected) {
        const snippet = `[${selected}](https://)`;
        const nextText = text.slice(0, from) + snippet + text.slice(to);
        const urlStart = from + selected.length + 3;
        return { text: nextText, selectionStart: urlStart, selectionEnd: urlStart + 'https://'.length };
      }
      const snippet = `[](https://)`;
      const nextText = text.slice(0, from) + snippet + text.slice(to);
      return { text: nextText, selectionStart: from + 1, selectionEnd: from + 1 };
    }

    case 'image': {
      const selected = text.slice(from, to);
      if (isLatex) {
        const path = selected || 'image.png';
        const snippet = `\\includegraphics[width=0.8\\linewidth]{${path}}`;
        const nextText = text.slice(0, from) + snippet + text.slice(to);
        const start = from + '\\includegraphics[width=0.8\\linewidth]{'.length;
        return { text: nextText, selectionStart: start, selectionEnd: start + path.length };
      }
      const alt = selected || 'alt';
      const snippet = `![${alt}](path/to/image.png)`;
      const nextText = text.slice(0, from) + snippet + text.slice(to);
      const urlStart = from + alt.length + 4;
      return {
        text: nextText,
        selectionStart: urlStart,
        selectionEnd: urlStart + 'path/to/image.png'.length,
      };
    }

    case 'footnote': {
      if (isLatex) {
        return applyInlineWrap(text, from, to, '\\footnote{', '}');
      }
      const snippet = '[^1]';
      const nextText = text.slice(0, from) + snippet + text.slice(to);
      return { text: nextText, selectionStart: from + 2, selectionEnd: from + 3 };
    }

    case 'comment':
      return isLatex
        ? applyLineTransform(text, from, to, (lines) =>
            lines.map((l) => (l.startsWith('% ') ? l.slice(2) : `% ${l}`)),
          )
        : applyInlineWrap(text, from, to, '%% ', ' %%');
  }
}
