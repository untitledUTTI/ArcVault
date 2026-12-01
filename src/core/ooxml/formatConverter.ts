import type { EditorFormat } from '../../types/archive';

/**
 * Converts between Markdown and LaTeX representations for dual-format backup sync.
 */
export function markdownToLatex(md: string): string {
  const lines = md.split('\n');
  const out: string[] = [];
  let inTable = false;
  let tableRows: string[][] = [];
  let inQuote = false;
  let quoteLines: string[] = [];

  const convertInline = (raw: string): string =>
    raw
      .replace(/\*\*(.+?)\*\*/g, '\\textbf{$1}')
      .replace(/\*(.+?)\*/g, '\\textit{$1}');

  const flushTable = () => {
    if (!inTable || tableRows.length === 0) return;
    const cols = tableRows[0].length;
    out.push(`\\begin{table}[htbp]`);
    out.push(`\\centering`);
    out.push(`\\begin{tabular}{${'l'.repeat(cols)}}`);
    out.push(`\\hline`);
    tableRows.forEach((row, idx) => {
      out.push(`${row.join(' & ')} \\\\`);
      if (idx === 0) out.push(`\\hline`);
    });
    out.push(`\\hline`);
    out.push(`\\end{tabular}`);
    out.push(`\\end{table}`);
    inTable = false;
    tableRows = [];
  };

  const flushQuote = () => {
    if (!inQuote || quoteLines.length === 0) return;
    out.push('\\begin{quote}');
    for (const ql of quoteLines) {
      out.push(convertInline(ql));
    }
    out.push('\\end{quote}');
    inQuote = false;
    quoteLines = [];
  };

  for (const line of lines) {
    const trimmed = line.trim();

    if (/^<!--\s*arc:page-break\s*-->$/i.test(trimmed)) {
      if (inTable) flushTable();
      if (inQuote) flushQuote();
      out.push('\\newpage');
      continue;
    }
    const secBreakMatch = trimmed.match(/^<!--\s*arc:section-break(?:\s+([^>]*?))?\s*-->$/i);
    if (secBreakMatch) {
      if (inTable) flushTable();
      if (inQuote) flushQuote();
      const attrs = secBreakMatch[1]?.trim();
      out.push(attrs ? `% arc:section-break ${attrs}` : '% arc:section-break');
      continue;
    }
    const tocMatch = trimmed.match(/^<!--\s*arc:toc(?:\s+([^>]*?))?\s*-->$/i);
    if (tocMatch) {
      if (inTable) flushTable();
      if (inQuote) flushQuote();
      const attrs = tocMatch[1]?.trim();
      out.push(attrs ? `% arc:toc ${attrs}` : '% arc:toc');
      continue;
    }

    if (/^\s*>/.test(line)) {
      if (inTable) flushTable();
      inQuote = true;
      quoteLines.push(line.replace(/^\s*>\s?/, ''));
      continue;
    } else if (inQuote) {
      flushQuote();
    }

    if (trimmed.startsWith('|') && trimmed.endsWith('|')) {
      const cells = trimmed
        .slice(1, -1)
        .split('|')
        .map((c) => c.trim());
      // Skip separator row like | --- | --- |
      if (cells.every((c) => /^:?-+:?$/.test(c))) {
        inTable = true;
        continue;
      }
      inTable = true;
      tableRows.push(cells);
      continue;
    } else if (inTable) {
      flushTable();
    }

    const h1 = line.match(/^#\s+(.+)$/);
    if (h1) {
      out.push(`\\section{${h1[1]}}`);
      continue;
    }
    const h2 = line.match(/^##\s+(.+)$/);
    if (h2) {
      out.push(`\\subsection{${h2[1]}}`);
      continue;
    }
    const h3 = line.match(/^###\s+(.+)$/);
    if (h3) {
      out.push(`\\subsubsection{${h3[1]}}`);
      continue;
    }

    const img = line.match(/^!\[(.*?)\]\((.*?)\)$/);
    if (img) {
      out.push(`\\begin{figure}[htbp]\n\\centering\n\\includegraphics{${img[2]}}\n\\caption{${img[1]}}\n\\end{figure}`);
      continue;
    }

    const fn = line.match(/^\[\^fn(\d+)\]:\s*(.+)$/);
    if (fn) {
      out.push(`% [Footnote ${fn[1]}]: ${fn[2]}`);
      continue;
    }

    out.push(convertInline(line));
  }

  if (inQuote) flushQuote();
  if (inTable) flushTable();
  return out.join('\n');
}

export function latexToMarkdown(tex: string): string {
  const lines = tex.split('\n');
  const out: string[] = [];
  let inQuote = false;

  const convertInline = (raw: string): string =>
    raw
      .replace(/\\textbf\{(.+?)\}/g, '**$1**')
      .replace(/\\textit\{(.+?)\}/g, '*$1*')
      .replace(/\s*\\\\$/, '');

  for (const line of lines) {
    const trimmed = line.trim();
    if (/^\\(?:newpage|clearpage)\b/.test(trimmed) || /^%\s*arc:page-break\b/i.test(trimmed)) {
      out.push('<!-- arc:page-break -->');
      continue;
    }
    const secBreakMatch = trimmed.match(/^%\s*arc:section-break(?:\s+(.*))?$/i);
    if (secBreakMatch) {
      const attrs = secBreakMatch[1]?.trim();
      out.push(attrs ? `<!-- arc:section-break ${attrs} -->` : '<!-- arc:section-break -->');
      continue;
    }
    const tocCommentMatch = trimmed.match(/^%\s*arc:toc(?:\s+(.*))?$/i);
    if (tocCommentMatch) {
      const attrs = tocCommentMatch[1]?.trim();
      out.push(attrs ? `<!-- arc:toc ${attrs} -->` : '<!-- arc:toc -->');
      continue;
    }
    if (/^\\tableofcontents\b/.test(trimmed)) {
      out.push('<!-- arc:toc id="toc-1" -->');
      continue;
    }

    const inlineQuote = trimmed.match(/^\\begin\{quote\}([\s\S]*)\\end\{quote\}$/);
    if (inlineQuote) {
      const inner = inlineQuote[1].trim();
      if (inner) {
        for (const ql of inner.split('\n')) {
          out.push(`> ${convertInline(ql.trim())}`);
        }
      }
      continue;
    }
    if (/^\\begin\{quote\}\s*$/.test(trimmed)) {
      inQuote = true;
      continue;
    }
    if (/^\\end\{quote\}\s*$/.test(trimmed)) {
      inQuote = false;
      continue;
    }
    if (inQuote) {
      if (trimmed) {
        out.push(`> ${convertInline(trimmed)}`);
      }
      continue;
    }

    const s1 = line.match(/^\\section\{(.+)\}$/);
    if (s1) {
      out.push(`# ${s1[1]}`);
      continue;
    }
    const s2 = line.match(/^\\subsection\{(.+)\}$/);
    if (s2) {
      out.push(`## ${s2[1]}`);
      continue;
    }
    const s3 = line.match(/^\\subsubsection\{(.+)\}$/);
    if (s3) {
      out.push(`### ${s3[1]}`);
      continue;
    }
    if (
      /^\\begin\{(table|tabular|figure)\}/.test(line) ||
      /^\\end\{(table|tabular|figure)\}/.test(line) ||
      line.trim() === '\\centering' ||
      line.trim() === '\\hline'
    ) {
      continue;
    }
    const fnComment = line.match(/^%\s*\[Footnote (\d+)\]:\s*(.+)$/);
    if (fnComment) {
      out.push(`[^fn${fnComment[1]}]: ${fnComment[2]}`);
      continue;
    }
    out.push(convertInline(line));
  }

  return out.join('\n');
}

export function syncFormatText(
  sourceText: string,
  fromFormat: EditorFormat,
  toFormat: EditorFormat,
): string {
  if (fromFormat === toFormat) return sourceText;
  return fromFormat === 'markdown' ? markdownToLatex(sourceText) : latexToMarkdown(sourceText);
}
